//! ZjuAssist：浙大统一身份认证登录 + 学在浙大 / 智云课堂 / 教务网全部接口。
//! 移植自 docs/upstream/src/zju_assist.rs，去 Tauri 化、改用 ZlaError、硬化跨 FFI 的 panic 点。
//!
//! 设计：本类型 `Clone` 廉价（共享同一个 cookie Jar），并发下载时各任务持有副本。

use crate::error::{Result, ZlaError};
use crate::model::{Subject, SubtitleContent};
use crate::utils::rsa_no_padding;
use percent_encoding::percent_decode_str;
use regex::Regex;
use reqwest::cookie::{CookieStore, Jar};
use reqwest::header::{HeaderMap, AUTHORIZATION, USER_AGENT};
use reqwest::{Client, Method, RequestBuilder, Response};
use serde::Serialize;
use serde_json::Value;
use std::cmp::min;
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const UA: &str = "Mozilla/5.0 (X11; Linux x86_64; rv:88.0) Gecko/20100101 Firefox/88.0";

fn default_headers() -> HeaderMap {
    let mut headers = HeaderMap::new();
    headers.insert(USER_AGENT, UA.parse().unwrap());
    headers
}

// ---- 小工具：把 serde_json::Value 的必需字段取出，缺失即报错（避免 .unwrap() panic 过 FFI）----

fn req_str<'a>(v: &'a Value, key: &str) -> Result<&'a str> {
    v.get(key)
        .and_then(|x| x.as_str())
        .ok_or_else(|| ZlaError::unexpected(format!("缺少字符串字段 `{key}`")))
}
fn req_i64(v: &Value, key: &str) -> Result<i64> {
    v.get(key)
        .and_then(|x| x.as_i64())
        .ok_or_else(|| ZlaError::unexpected(format!("缺少整数字段 `{key}`")))
}
fn req_arr<'a>(v: &'a Value, key: &str) -> Result<&'a Vec<Value>> {
    v.get(key)
        .and_then(|x| x.as_array())
        .ok_or_else(|| ZlaError::unexpected(format!("字段 `{key}` 不是数组")))
}
/// classroom 接口里 id/sub_id 是字符串，需要 parse 成 i64
fn str_field_to_i64(v: &Value, key: &str) -> Result<i64> {
    req_str(v, key)?
        .parse::<i64>()
        .map_err(|_| ZlaError::unexpected(format!("字段 `{key}` 不是合法整数")))
}

#[derive(Clone)]
pub struct ZjuAssist {
    jar: Arc<Jar>,
    have_login: bool,
    username: String,
    password: String,
    proxy_first: bool,
}

/// 双 Client（系统代理 / 直连）竞速重试的请求构造器。移植自原版 ZjuRequestBuilder。
pub struct ZjuRequestBuilder {
    first: RequestBuilder,
    second: RequestBuilder,
}

impl ZjuRequestBuilder {
    fn new(client: &ZjuAssist, method: Method, url: String, proxy_first: bool) -> Self {
        let client_default = Client::builder()
            .cookie_provider(Arc::clone(&client.jar))
            .default_headers(default_headers())
            .build()
            .expect("build default client");
        let client_no_proxy = Client::builder()
            .cookie_provider(Arc::clone(&client.jar))
            .default_headers(default_headers())
            .no_proxy()
            .build()
            .expect("build no_proxy client");
        if proxy_first {
            Self {
                first: client_default.request(method.clone(), &url),
                second: client_no_proxy.request(method, &url),
            }
        } else {
            Self {
                first: client_no_proxy.request(method.clone(), &url),
                second: client_default.request(method, &url),
            }
        }
    }

    pub fn headers(mut self, headers: HeaderMap) -> Self {
        self.first = self.first.headers(headers.clone());
        self.second = self.second.headers(headers);
        self
    }

    pub fn form<T: Serialize + ?Sized>(mut self, form: &T) -> Self {
        self.first = self.first.form(form);
        self.second = self.second.form(form);
        self
    }

    /// 总共 6 次重试：proxy/no_proxy 交替，指数退避。移植自原版。
    pub async fn send(self) -> Result<Response> {
        let first = self.first;
        let second = self.second;
        let mut res = first.try_clone().unwrap().send().await;
        let mut retries = 5;
        let mut delay = 100u64;
        while res.is_err() && retries > 0 {
            retries -= 1;
            tokio::time::sleep(Duration::from_millis(delay)).await;
            res = if retries % 2 == 0 {
                second.try_clone().unwrap().send().await
            } else {
                first.try_clone().unwrap().send().await
            };
            delay *= 2;
        }
        res.map_err(ZlaError::from)
    }
}

impl Default for ZjuAssist {
    fn default() -> Self {
        Self::new()
    }
}

impl ZjuAssist {
    pub fn new() -> Self {
        Self {
            jar: Arc::new(Jar::default()),
            have_login: false,
            username: String::new(),
            password: String::new(),
            proxy_first: true,
        }
    }

    fn request(&self, method: Method, url: impl Into<String>) -> ZjuRequestBuilder {
        ZjuRequestBuilder::new(self, method, url.into(), self.proxy_first)
    }
    pub fn get(&self, url: impl Into<String>) -> ZjuRequestBuilder {
        self.request(Method::GET, url)
    }
    pub fn post(&self, url: impl Into<String>) -> ZjuRequestBuilder {
        self.request(Method::POST, url)
    }

    pub fn is_login(&self) -> bool {
        self.have_login
    }
    pub fn get_username(&self) -> String {
        self.username.clone()
    }

    // ---------------- 登录 ----------------

    pub async fn login(&mut self, username: &str, password: &str) -> Result<()> {
        if self.have_login {
            return Ok(());
        }

        let res = self.get("https://zjuam.zju.edu.cn/cas/login").send().await?;
        let mut text = res.text().await?;
        if !text.contains("统一身份认证平台") {
            self.logout();
            let res = self.get("https://zjuam.zju.edu.cn/cas/login").send().await?;
            text = res.text().await?;
            if !text.contains("统一身份认证平台") {
                return Err(ZlaError::LoginFailed("无法访问统一身份认证平台".into()));
            }
        }

        let re = Regex::new(r#"<input type="hidden" name="execution" value="(.*?)" />"#).unwrap();
        let execution = re
            .captures(&text)
            .and_then(|cap| cap.get(1).map(|m| m.as_str()))
            .ok_or_else(|| ZlaError::LoginFailed("未找到 execution".into()))?;

        let res = self
            .get("https://zjuam.zju.edu.cn/cas/v2/getPubKey")
            .send()
            .await?;
        let json: Value = res.json().await?;
        let modulus = req_str(&json, "modulus")?;
        let exponent = req_str(&json, "exponent")?;
        let rsapwd = rsa_no_padding(password, modulus, exponent)?;

        let data = [
            ("username", username),
            ("password", &rsapwd),
            ("execution", execution),
            ("_eventId", "submit"),
            ("authcode", ""),
        ];
        let res = self
            .post("https://zjuam.zju.edu.cn/cas/login")
            .form(&data)
            .send()
            .await?;

        if res.text().await?.contains("统一身份认证平台") {
            return Err(ZlaError::LoginFailed("学号或密码错误".into()));
        }

        // 预热各子系统 SSO cookie：三者相互独立，并发执行以缩短登录耗时
        // （每个 .send() 拥有自身克隆的请求构造器，不借用 self，可安全 try_join）
        let warm_courses = self.get("https://courses.zju.edu.cn/user/courses").send();
        let warm_classroom = self
            .get("https://tgmedia.cmc.zju.edu.cn/index.php?r=auth/login&auType=cmc&tenant_code=112&forward=https%3A%2F%2Fclassroom.zju.edu.cn%2F")
            .send();
        let warm_zdbk = self
            .post("https://zjuam.zju.edu.cn/cas/login?service=https://zdbk.zju.edu.cn/jwglxt/xtgl/login_ssologin.html")
            .send();
        tokio::try_join!(warm_courses, warm_classroom, warm_zdbk)?;

        self.have_login = true;
        self.username = username.to_string();
        self.password = password.to_string();
        Ok(())
    }

    pub fn logout(&mut self) {
        self.jar = Arc::new(Jar::default());
        self.have_login = false;
        self.username.clear();
        self.password.clear();
    }

    pub async fn relogin(&mut self) -> Result<()> {
        if !self.have_login {
            return Err(ZlaError::NotLogin);
        }
        let username = self.username.clone();
        let password = self.password.clone();
        let jar = Arc::clone(&self.jar);
        self.logout();
        let res = self.login(&username, &password).await;
        if res.is_err() {
            // 回滚到旧会话
            self.username = username;
            self.password = password;
            self.jar = jar;
            self.have_login = true;
        }
        res
    }

    fn ensure_login(&self) -> Result<()> {
        if self.have_login {
            Ok(())
        } else {
            Err(ZlaError::NotLogin)
        }
    }

    // ---------------- 学在浙大 ----------------

    pub async fn get_courses(&self) -> Result<Vec<Value>> {
        self.ensure_login()?;
        let base = "https://courses.zju.edu.cn/api/my-courses?conditions=%7B%22status%22:%5B%22ongoing%22,%22notStarted%22%5D,%22keyword%22:%22%22,%22classify_type%22:%22recently_started%22,%22display_studio_list%22:false%7D&fields=id,name,course_code,department(id,name),grade(id,name),klass(id,name),course_type,cover,small_cover,start_date,end_date,is_started,is_closed,academic_year_id,semester_id,credit,compulsory,second_name,display_name,created_user(id,name),org(is_enterprise_or_organization),org_id,public_scope,audit_status,audit_remark,can_withdraw_course,imported_from,allow_clone,is_instructor,is_team_teaching,is_default_course_cover,instructors(id,name,email,avatar_small_url),course_attributes(teaching_class_name,is_during_publish_period,copy_status,tip,data),user_stick_course_record(id),classroom_schedule&page_size=100&showScorePassedStatus=false";
        let mut courses = Vec::new();
        let res = self.get(format!("{base}&page=1")).send().await?;
        let json: Value = res.json().await?;
        courses.extend(req_arr(&json, "courses")?.iter().cloned());
        let pages = json["pages"].as_i64().unwrap_or(1);
        for page in 2..=pages {
            let res = self.get(format!("{base}&page={page}")).send().await?;
            let json: Value = res.json().await?;
            courses.extend(req_arr(&json, "courses")?.iter().cloned());
        }
        Ok(courses)
    }

    pub async fn get_academic_year_list(&self) -> Result<Vec<Value>> {
        self.ensure_login()?;
        let res = self
            .get("https://courses.zju.edu.cn/api/my-academic-years?fields=id,name,sort,is_active")
            .send()
            .await?;
        let json: Value = res.json().await?;
        Ok(req_arr(&json, "academic_years")?.iter().cloned().collect())
    }

    pub async fn get_semester_list(&self) -> Result<Vec<Value>> {
        self.ensure_login()?;
        let res = self
            .get("https://courses.zju.edu.cn/api/my-semesters?")
            .send()
            .await?;
        let json: Value = res.json().await?;
        Ok(req_arr(&json, "semesters")?.iter().cloned().collect())
    }

    pub async fn get_activities_uploads(&self, course_id: i64) -> Result<Vec<Value>> {
        self.ensure_login()?;
        let res = self
            .get(format!(
                "https://courses.zju.edu.cn/api/courses/{course_id}/activities"
            ))
            .send()
            .await?;
        let json: Value = res.json().await?;
        let mut uploads = Vec::new();
        for activity in req_arr(&json, "activities")? {
            if let Some(arr) = activity["uploads"].as_array() {
                uploads.extend(arr.iter().cloned());
            }
        }
        Ok(uploads)
    }

    pub async fn get_homework_uploads(&self, course_id: i64) -> Result<Vec<Value>> {
        self.ensure_login()?;
        let url = |page: i64| format!("https://courses.zju.edu.cn/api/courses/{course_id}/homework-activities?conditions=%7B%22itemsSortBy%22:%7B%22predicate%22:%22module%22,%22reverse%22:false%7D%7D&page={page}&page_size=20&reloadPage=false");
        let mut uploads = Vec::new();
        let res = self.get(url(1)).send().await?;
        let json: Value = res.json().await?;
        for hw in req_arr(&json, "homework_activities")? {
            if let Some(arr) = hw["uploads"].as_array() {
                uploads.extend(arr.iter().cloned());
            }
        }
        let pages = json["pages"].as_i64().unwrap_or(1);
        for page in 2..=pages {
            let res = self.get(url(page)).send().await?;
            let json: Value = res.json().await?;
            for hw in req_arr(&json, "homework_activities")? {
                if let Some(arr) = hw["uploads"].as_array() {
                    uploads.extend(arr.iter().cloned());
                }
            }
        }
        Ok(uploads)
    }

    pub async fn get_todo_list(&self) -> Result<Vec<Value>> {
        self.ensure_login()?;
        let res = self
            .get("https://courses.zju.edu.cn/api/todos?no-intercept=true")
            .send()
            .await?;
        let json: Value = res.json().await?;
        Ok(req_arr(&json, "todo_list")?.iter().cloned().collect())
    }

    /// 拿到课件下载流响应（优先 reference blob，回退预览 blob），最多 5 次指数退避。
    pub async fn get_uploads_response(&self, id: i64, reference_id: i64) -> Result<Response> {
        const MAX_RETRIES: usize = 5;
        let mut delay = 100u64;
        for _ in 0..MAX_RETRIES {
            let res = self
                .get(format!(
                    "https://courses.zju.edu.cn/api/uploads/reference/{reference_id}/blob"
                ))
                .send()
                .await?;
            let res = if res.status().is_success() {
                res
            } else {
                self.get(format!("https://courses.zju.edu.cn/api/uploads/{id}/blob"))
                    .send()
                    .await?
            };
            if res.status().is_success() {
                return Ok(res);
            }
            tokio::time::sleep(Duration::from_millis(delay)).await;
            delay *= 2;
        }
        Err(ZlaError::other("获取下载响应失败"))
    }

    // ---------------- 智云课堂 ----------------

    /// 从 classroom 域 cookie 里提取 _token。
    pub fn get_token(&self) -> Result<String> {
        self.ensure_login()?;
        let url = url::Url::parse("https://classroom.zju.edu.cn")
            .map_err(|e| ZlaError::other(e.to_string()))?;
        let cookies = self
            .jar
            .cookies(&url)
            .ok_or_else(|| ZlaError::other("未找到 classroom cookie，请重新登录"))?;
        let cookie_str = percent_decode_str(cookies.to_str().unwrap_or(""))
            .decode_utf8_lossy()
            .to_string();
        let re = Regex::new(r#"\{i:\d+;s:\d+:"_token";i:\d+;s:\d+:"(.+?)";\}"#).unwrap();
        re.captures(&cookie_str)
            .and_then(|cap| cap.get(1).map(|m| m.as_str().to_string()))
            .ok_or_else(|| ZlaError::other("未找到 token，请重新登录"))
    }

    pub async fn keep_classroom_alive(&mut self) -> Result<()> {
        self.ensure_login()?;
        if self.get_token().is_err() {
            self.relogin().await?;
        }
        Ok(())
    }

    fn bearer_headers(&self) -> Result<HeaderMap> {
        let token = self.get_token()?;
        let mut headers = default_headers();
        headers.insert(
            AUTHORIZATION,
            format!("Bearer {token}")
                .parse()
                .map_err(|_| ZlaError::other("非法 token"))?,
        );
        Ok(headers)
    }

    /// classroom 接口里 course/sub 的 id 都是字符串，需 parse。
    fn subject_from(course: &Value) -> Result<Subject> {
        let course_id = str_field_to_i64(course, "id")?;
        let course_name = req_str(course, "title")?.replace('/', "_");
        let sub_id = str_field_to_i64(course, "sub_id")?;
        let sub_name = req_str(course, "sub_title")?.replace('/', "_");
        let lecturer_name = req_str(course, "realname")?.to_string();
        Ok(Subject {
            course_id,
            course_name,
            sub_id,
            sub_name,
            lecturer_name,
            path: String::new(),
            ppt_image_urls: Vec::new(),
        })
    }

    pub async fn get_month_subs(&self, month: &str) -> Result<Vec<Subject>> {
        self.ensure_login()?;
        let headers = self.bearer_headers()?;
        let res = self
            .get(format!(
                "https://classroom.zju.edu.cn/courseapi/v2/course-live/get-my-course-month?month={month}"
            ))
            .headers(headers)
            .send()
            .await?;
        let json: Value = res.json().await?;
        let mut subs = Vec::new();
        for day in req_arr(&json, "list")? {
            if let Some(courses) = day["course"].as_array() {
                for course in courses {
                    subs.push(Self::subject_from(course)?);
                }
            }
        }
        Ok(subs)
    }

    pub async fn get_range_subs(&self, start: &str, end: &str) -> Result<Vec<Subject>> {
        self.ensure_login()?;
        let headers = self.bearer_headers()?;
        let start = chrono::NaiveDate::parse_from_str(start, "%Y-%m-%d")
            .map_err(|e| ZlaError::other(format!("start 日期格式错误: {e}")))?;
        let end = chrono::NaiveDate::parse_from_str(end, "%Y-%m-%d")
            .map_err(|e| ZlaError::other(format!("end 日期格式错误: {e}")))?;
        let mut subs = Vec::new();
        let mut date = start;
        while date <= end {
            let res = self
                .get(format!(
                    "https://classroom.zju.edu.cn/courseapi/v2/course-live/get-my-course-day?day={}",
                    date.format("%Y-%m-%d")
                ))
                .headers(headers.clone())
                .send()
                .await?;
            let json: Value = res.json().await?;
            if let Some(list) = json["list"].as_object() {
                for data in list.values() {
                    if let Some(courses) = data["course"].as_array() {
                        for course in courses {
                            subs.push(Self::subject_from(course)?);
                        }
                    }
                }
            }
            date += chrono::Duration::try_days(1).unwrap();
        }
        Ok(subs)
    }

    /// 拿 classroom 用户信息（account / id / tenant_id / phone）。
    async fn classroom_infosimple(&self, headers: &HeaderMap) -> Result<Value> {
        let res = self
            .get("https://classroom.zju.edu.cn/userapi/v1/infosimple")
            .headers(headers.clone())
            .send()
            .await?;
        Ok(res.json().await?)
    }

    pub async fn search_courses(&self, course_name: &str, teacher_name: &str) -> Result<Vec<Value>> {
        self.ensure_login()?;
        let headers = self.bearer_headers()?;
        let info = self.classroom_infosimple(&headers).await?;
        let account = req_str(&info["params"], "account")?;
        let user_id = req_i64(&info["params"], "id")?;

        let mk_url = |page: i64| {
            let random: f64 = rand::random();
            format!("https://classroom.zju.edu.cn/pptnote/v1/searchlist?tenant_id=112&user_id={user_id}&user_name={account}&page={page}&per_page=16&title={course_name}&realname={teacher_name}&trans=&tenant_code=112&randomKey={random}")
        };

        let res = self.get(mk_url(1)).headers(headers.clone()).send().await?;
        let json: Value = res.json().await?;
        if json["code"].as_i64().unwrap_or(-1) != 0 {
            return Err(ZlaError::other(
                json["msg"].as_str().unwrap_or("搜索失败").to_string(),
            ));
        }
        let mut courses = Vec::new();
        courses.extend(req_arr(&json["total"], "list")?.iter().cloned());
        let total = json["total"]["total"].as_i64().unwrap_or(0);
        let mut page = 1;
        while (courses.len() as i64) < total {
            page += 1;
            let res = self.get(mk_url(page)).headers(headers.clone()).send().await?;
            let json: Value = res.json().await?;
            courses.extend(req_arr(&json["total"], "list")?.iter().cloned());
        }
        Ok(courses)
    }

    pub async fn get_course_subs(&self, course_id: i64) -> Result<Vec<Subject>> {
        self.ensure_login()?;
        let headers = self.bearer_headers()?;
        let info = self.classroom_infosimple(&headers).await?;
        let account = req_str(&info["params"], "account")?;

        let res = self
            .get(format!(
                "https://yjapi.cmc.zju.edu.cn/courseapi/v3/multi-search/get-course-detail?course_id={course_id}&student={account}"
            ))
            .headers(headers)
            .send()
            .await?;
        let json: Value = res.json().await?;
        let data = json["data"]
            .as_object()
            .ok_or_else(|| ZlaError::unexpected("data 不是对象"))?;
        let course_name = req_str(&json["data"], "title")?.replace('/', "_");
        let sub_list = data
            .get("sub_list")
            .and_then(|v| v.as_object())
            .ok_or_else(|| ZlaError::unexpected("sub_list 不是对象"))?;

        let mut subs = Vec::new();
        // 四层嵌套：年 -> 月 -> 周 -> sub[]
        for (_, year_data) in sub_list {
            for (_, month_data) in year_data.as_object().into_iter().flatten() {
                for (_, week_data) in month_data.as_object().into_iter().flatten() {
                    for sub in week_data.as_array().into_iter().flatten() {
                        let sub_id = str_field_to_i64(sub, "id")?;
                        let sub_name = req_str(sub, "sub_title")?.replace('/', "_");
                        let lecturer_name = req_str(sub, "lecturer_name")?.to_string();
                        subs.push(Subject {
                            course_id,
                            course_name: course_name.clone(),
                            sub_id,
                            sub_name,
                            lecturer_name,
                            path: String::new(),
                            ppt_image_urls: Vec::new(),
                        });
                    }
                }
            }
        }
        Ok(subs)
    }

    pub async fn get_ppt_urls(&self, course_id: i64, sub_id: i64) -> Result<Vec<String>> {
        let mk_url = |page: i64| format!("https://classroom.zju.edu.cn/pptnote/v1/schedule/search-ppt?course_id={course_id}&sub_id={sub_id}&page={page}&per_page=100");
        let mut urls = Vec::new();
        let res = self.get(mk_url(1)).send().await?;
        let json: Value = res.json().await?;
        let total_ppt = json["total"].as_i64().unwrap_or(0) as usize;
        let extract = |list: &Vec<Value>, urls: &mut Vec<String>| -> Result<()> {
            for item in list {
                let content_str = req_str(item, "content")?;
                let content: Value = serde_json::from_str(content_str)?;
                let url = req_str(&content, "pptimgurl")?;
                urls.push(url.to_string());
            }
            Ok(())
        };
        extract(req_arr(&json, "list")?, &mut urls)?;

        let mut page = 1;
        let mut retries = 5;
        while urls.len() < total_ppt {
            page += 1;
            let res = self.get(mk_url(page)).send().await?;
            let json: Value = res.json().await?;
            let should_have = min(100, total_ppt - urls.len());
            let list = req_arr(&json, "list")?;
            if list.len() != should_have {
                page -= 1;
                retries -= 1;
                if retries == 0 {
                    return Err(ZlaError::other(format!(
                        "获取 PPT 失败 course_id={course_id} sub_id={sub_id}，请稍后重试"
                    )));
                }
                tokio::time::sleep(Duration::from_millis(200)).await;
                continue;
            }
            extract(list, &mut urls)?;
        }
        Ok(urls)
    }

    /// 智云回放：返回视频流响应（含 t= 鉴权签名）。
    pub async fn get_playback_response(&self, course_id: i64, sub_id: i64) -> Result<Response> {
        self.ensure_login()?;
        let res = self
            .get(format!(
                "https://classroom.zju.edu.cn/courseapi/v3/portal-home-setting/get-sub-info?course_id={course_id}&sub_id={sub_id}"
            ))
            .send()
            .await?;
        let json: Value = res.json().await?;
        let url = json["data"]["content"]["save_playback"]["contents"]
            .as_str()
            .ok_or_else(|| ZlaError::unexpected("未找到回放地址"))?;

        let info = self
            .classroom_infosimple(&default_headers())
            .await?;
        let id = req_i64(&info["params"], "id")?.to_string();
        let tenant_id = req_i64(&info["params"], "tenant_id")?.to_string();
        let phone = req_str(&info["params"], "phone")?;

        let signed = crate::utils::get_auth_play_url(url, &id, &tenant_id, phone)?;
        Ok(self.get(signed).send().await?)
    }

    // ---------------- 教务网 zdbk ----------------

    pub async fn check_evaluation_done(&mut self) -> Result<bool> {
        self.ensure_login()?;
        let url = format!(
            "https://zdbk.zju.edu.cn/jwglxt/xtgl/index_cxMyCosJxpj.html?gnmkdm=N5083&su={}",
            self.username
        );
        let text = self.post(url.clone()).send().await?.text().await?;
        let json: std::result::Result<Value, _> = serde_json::from_str(&text);
        let json = match json {
            std::result::Result::Ok(j) => j,
            std::result::Result::Err(_) => {
                self.relogin().await?;
                let text = self.post(url).send().await?.text().await?;
                serde_json::from_str(&text)
                    .map_err(|_| ZlaError::other("检查评教状态失败"))?
            }
        };
        Ok(json["result"].as_str().unwrap_or("") == "1")
    }

    pub async fn get_score(&mut self) -> Result<Vec<Value>> {
        self.ensure_login()?;
        let nd = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_millis().to_string())
            .unwrap_or_default();
        let data = [
            ("xn", ""),
            ("xq", ""),
            ("zscjl", ""),
            ("zscjr", ""),
            ("_search", "false"),
            ("nd", nd.as_str()),
            ("queryModel.showCount", "5000"),
            ("queryModel.currentPage", "1"),
            ("queryModel.sortName", "xkkh"),
            ("queryModel.sortOrder", "asc"),
            ("time", "1"),
        ];
        let url = format!(
            "https://zdbk.zju.edu.cn/jwglxt/cxdy/xscjcx_cxXscjIndex.html?doType=query&gnmkdm=N508301&su={}",
            self.username
        );
        let text = self.post(url).form(&data).send().await?.text().await?;
        let json: std::result::Result<Value, _> = serde_json::from_str(&text);
        let json = match json {
            std::result::Result::Ok(j) => j,
            std::result::Result::Err(_) => {
                self.relogin().await?;
                let url = format!(
                    "https://zdbk.zju.edu.cn/jwglxt/cxdy/xscjcx_cxXscjIndex.html?doType=query&gnmkdm=N5083&su={}",
                    self.username
                );
                let text = self.post(url).form(&data).send().await?.text().await?;
                serde_json::from_str(&text).map_err(|_| ZlaError::other("获取成绩失败"))?
            }
        };
        Ok(req_arr(&json, "items")?.iter().cloned().collect())
    }

    // ---------------- 字幕 ----------------

    pub async fn get_subtitle(&self, sub_id: i64) -> Result<Vec<SubtitleContent>> {
        let url = format!(
            "https://yjapi.cmc.zju.edu.cn/courseapi/v3/web-socket/search-trans-result?sub_id={sub_id}&format=json"
        );
        let res = self.get(url).send().await?;
        let json: Value = res.json().await?;
        let code = json["code"].as_i64().unwrap_or(-1);
        if code != 0 {
            return Err(ZlaError::other(format!("获取字幕失败，错误代码: {code}")));
        }
        let mut out = Vec::new();
        if let Some(first) = json["list"].as_array().and_then(|l| l.first()) {
            if let Some(all) = first["all_content"].as_array() {
                for c in all {
                    out.push(SubtitleContent {
                        begin_sec: c["BeginSec"].as_u64().unwrap_or(0),
                        end_sec: c["EndSec"].as_u64().unwrap_or(0),
                        text: c["Text"].as_str().unwrap_or("").to_string(),
                        trans_text: c["TransText"].as_str().unwrap_or("").to_string(),
                    });
                }
            }
        }
        Ok(out)
    }
}

