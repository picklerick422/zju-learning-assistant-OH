//! libzla_core —— 浙大学习助手鸿蒙版的 Rust 核心。
//!
//! 模块分两层：
//! - **核心逻辑**（error/model/utils/zju_assist/downloader）：与 napi 无关，可在宿主平台 `cargo test`。
//! - **NAPI 导出层**（本文件下半部分，`#[cfg(target_env = "ohos")]`）：仅交叉编译到 ohos 目标时启用。
//!
//! 宿主测试：`cargo test`（不会编译 ffi 模块，也不拉 napi-ohos 依赖）。
//! 交叉编译：`ohrs build --release`（target = aarch64-unknown-linux-ohos，target_env=ohos，自动启用 ffi）。
//!
//! ⚠️ NAPI 导出层的具体写法（ThreadsafeFunction、async 返回类型等）必须以 **napi-ohos 官方文档**为准。
//! 本文件按 napi-rs 习惯写就，首次 `ohrs build` 时若有 API 差异，以 ohrs 脚手架生成的示例 + 文档为准修正。

pub mod downloader;
pub mod error;
pub mod model;
pub mod utils;
pub mod zju_assist;

// ===================== NAPI 导出层 =====================
// 仅当交叉编译到 ohos 目标（target_env = "ohos"）时编译，宿主 cargo test 不受影响。
#[cfg(target_env = "ohos")]
mod ffi {
    use crate::downloader;
    use crate::error::ZlaError;
    use crate::model::Upload;
    use crate::zju_assist::ZjuAssist;
    use napi_derive_ohos::napi;
    use napi_ohos::bindgen_prelude::*;
    use napi_ohos::threadsafe_function::{ThreadsafeFunction, ThreadsafeFunctionCallMode};
    use once_cell::sync::Lazy;
    use serde_json::Value;
    use tokio::sync::Mutex;

    /// 全局登录会话单例（替代原版 Tauri 的 app.manage State）。
    static ZJU: Lazy<Mutex<ZjuAssist>> = Lazy::new(|| Mutex::new(ZjuAssist::new()));

    /// ZlaError -> napi::Error
    fn to_napi(e: ZlaError) -> Error {
        Error::from_reason(e.to_string())
    }

    fn json_string(v: &Value) -> Result<String> {
        serde_json::to_string(v).map_err(|e| Error::from_reason(e.to_string()))
    }

    // ---------------- 会话 ----------------

    #[napi]
    pub async fn login(username: String, password: String) -> Result<()> {
        let mut zju = ZJU.lock().await;
        zju.login(&username, &password).await.map_err(to_napi)
    }

    #[napi]
    pub async fn logout() {
        let mut zju = ZJU.lock().await;
        zju.logout();
    }

    #[napi]
    pub async fn is_login() -> bool {
        ZJU.lock().await.is_login()
    }

    #[napi]
    pub async fn get_username() -> String {
        ZJU.lock().await.get_username()
    }

    // ---------------- 学在浙大 ----------------

    #[napi]
    pub async fn get_courses() -> Result<String> {
        let zju = ZJU.lock().await.clone();
        let list = zju.get_courses().await.map_err(to_napi)?;
        json_string(&Value::Array(list))
    }

    #[napi]
    pub async fn get_academic_year_list() -> Result<String> {
        let zju = ZJU.lock().await.clone();
        let list = zju.get_academic_year_list().await.map_err(to_napi)?;
        json_string(&Value::Array(list))
    }

    #[napi]
    pub async fn get_semester_list() -> Result<String> {
        let zju = ZJU.lock().await.clone();
        let list = zju.get_semester_list().await.map_err(to_napi)?;
        json_string(&Value::Array(list))
    }

    #[napi]
    pub async fn get_activities_uploads(course_id: String) -> Result<String> {
        let cid = parse_i64(&course_id)?;
        let zju = ZJU.lock().await.clone();
        let list = zju.get_activities_uploads(cid).await.map_err(to_napi)?;
        json_string(&Value::Array(list))
    }

    #[napi]
    pub async fn get_homework_uploads(course_id: String) -> Result<String> {
        let cid = parse_i64(&course_id)?;
        let zju = ZJU.lock().await.clone();
        let list = zju.get_homework_uploads(cid).await.map_err(to_napi)?;
        json_string(&Value::Array(list))
    }

    #[napi]
    pub async fn get_todo_list() -> Result<String> {
        let zju = ZJU.lock().await.clone();
        let list = zju.get_todo_list().await.map_err(to_napi)?;
        json_string(&Value::Array(list))
    }

    /// 把课程列表（JSON 字符串）展开成可下载文件清单 Upload[]（JSON 字符串）。
    /// 对应原版 controller::get_uploads_list（并发抓 activities，可选增量同步过滤）。
    #[napi]
    pub async fn get_uploads_list(
        courses_json: String,
        sync_upload: bool,
        save_path: String,
    ) -> Result<String> {
        use std::path::Path;
        let courses: Value =
            serde_json::from_str(&courses_json).map_err(|e| Error::from_reason(e.to_string()))?;
        let zju = ZJU.lock().await.clone();
        let mut all: Vec<Upload> = Vec::new();

        let course_arr = courses
            .as_array()
            .ok_or_else(|| Error::from_reason("courses 不是数组"))?;
        // 并发抓取每门课的 activities uploads
        let mut handles = Vec::new();
        for course in course_arr {
            let course_id = course["id"].as_i64().unwrap_or(0);
            let course_name = course["name"].as_str().unwrap_or("").replace('/', "-");
            let zju = zju.clone();
            let save_path = save_path.clone();
            handles.push(tokio::spawn(async move {
                let mut uploads = Vec::new();
                let activities = zju.get_activities_uploads(course_id).await?;
                for upload in activities {
                    let id = upload["id"].as_i64().unwrap_or(0);
                    let reference_id = upload["reference_id"].as_i64().unwrap_or(0);
                    let file_name = upload["name"].as_str().unwrap_or("").to_string();
                    let path = Path::new(&save_path)
                        .join(&course_name)
                        .to_string_lossy()
                        .to_string();
                    let size = upload["size"].as_u64().unwrap_or(1000);
                    uploads.push(Upload {
                        id,
                        reference_id,
                        file_name,
                        course_name: course_name.clone(),
                        path,
                        size,
                    });
                }
                Ok::<Vec<Upload>, ZlaError>(uploads)
            }));
        }
        for h in handles {
            let uploads = h
                .await
                .map_err(|e| Error::from_reason(e.to_string()))?
                .map_err(to_napi)?;
            all.extend(uploads);
        }

        // 增量同步：去掉已下载且大小匹配的
        if sync_upload {
            all.retain(|u| {
                let fp = Path::new(&u.path).join(&u.file_name);
                match std::fs::metadata(&fp) {
                    Ok(m) => m.len() != u.size,
                    Err(_) => true,
                }
            });
        }

        serde_json::to_string(&all).map_err(|e| Error::from_reason(e.to_string()))
    }

    // ---------------- 下载 ----------------

    /// 下载单个课件。`progress` 是 ArkTS 回调，收 Progress 的 JSON 字符串。
    #[napi]
    pub async fn start_download_upload(
        id: String,
        upload_json: String,
        sync_upload: bool,
        progress: ThreadsafeFunction<String>,
    ) -> Result<()> {
        let upload: Upload =
            serde_json::from_str(&upload_json).map_err(|e| Error::from_reason(e.to_string()))?;
        let zju = ZJU.lock().await.clone();
        // 直接把 ThreadsafeFunction move 进进度闭包；call(&self,..) 可在 Fn 闭包里反复调用，无需 clone。
        downloader::download_upload(zju, id, upload, sync_upload, move |p| {
            progress.call(Ok(p.to_json()), ThreadsafeFunctionCallMode::NonBlocking);
        })
        .await
        .map_err(to_napi)
    }

    #[napi]
    pub fn cancel_download(id: String) {
        downloader::cancel_download(&id);
    }

    // ---------------- 智云课堂 ----------------

    #[napi]
    pub async fn get_month_subs(month: String) -> Result<String> {
        let zju = ZJU.lock().await.clone();
        let subs = zju.get_month_subs(&month).await.map_err(to_napi)?;
        serde_json::to_string(&subs).map_err(|e| Error::from_reason(e.to_string()))
    }

    #[napi]
    pub async fn get_range_subs(start: String, end: String) -> Result<String> {
        let zju = ZJU.lock().await.clone();
        let subs = zju.get_range_subs(&start, &end).await.map_err(to_napi)?;
        serde_json::to_string(&subs).map_err(|e| Error::from_reason(e.to_string()))
    }

    #[napi]
    pub async fn search_courses(course_name: String, teacher_name: String) -> Result<String> {
        let zju = ZJU.lock().await.clone();
        let list = zju
            .search_courses(&course_name, &teacher_name)
            .await
            .map_err(to_napi)?;
        json_string(&Value::Array(list))
    }

    #[napi]
    pub async fn get_course_subs(course_id: String) -> Result<String> {
        let cid = parse_i64(&course_id)?;
        let zju = ZJU.lock().await.clone();
        let subs = zju.get_course_subs(cid).await.map_err(to_napi)?;
        serde_json::to_string(&subs).map_err(|e| Error::from_reason(e.to_string()))
    }

    #[napi]
    pub async fn get_sub_ppt_urls(course_id: String, sub_id: String) -> Result<String> {
        let cid = parse_i64(&course_id)?;
        let sid = parse_i64(&sub_id)?;
        let zju = ZJU.lock().await.clone();
        let urls = zju.get_ppt_urls(cid, sid).await.map_err(to_napi)?;
        serde_json::to_string(&urls).map_err(|e| Error::from_reason(e.to_string()))
    }

    // ---------------- 教务网 ----------------

    #[napi]
    pub async fn get_score() -> Result<String> {
        let mut zju = ZJU.lock().await;
        let items = zju.get_score().await.map_err(to_napi)?;
        json_string(&Value::Array(items))
    }

    #[napi]
    pub async fn check_evaluation_done() -> Result<bool> {
        let mut zju = ZJU.lock().await;
        zju.check_evaluation_done().await.map_err(to_napi)
    }

    // ---------------- 本地工具 ----------------

    /// PPT 图片合成 PDF。image_paths_json 是 string[] 的 JSON。
    #[napi]
    pub async fn images_to_pdf(image_paths_json: String, pdf_path: String) -> Result<()> {
        let paths: Vec<String> =
            serde_json::from_str(&image_paths_json).map_err(|e| Error::from_reason(e.to_string()))?;
        tokio::task::spawn_blocking(move || crate::utils::images_to_pdf(&paths, &pdf_path))
            .await
            .map_err(|e| Error::from_reason(e.to_string()))?
            .map_err(to_napi)
    }

    /// 导出待办为 .ics。todo_list_json 是 object[] 的 JSON。
    #[napi]
    pub async fn export_todo_ics(todo_list_json: String, ics_path: String) -> Result<()> {
        let todos: Vec<Value> =
            serde_json::from_str(&todo_list_json).map_err(|e| Error::from_reason(e.to_string()))?;
        crate::utils::export_todo_ics(&todos, &ics_path).map_err(to_napi)
    }

    fn parse_i64(s: &str) -> Result<i64> {
        s.parse::<i64>()
            .map_err(|_| Error::from_reason(format!("非法整数: {s}")))
    }
}
