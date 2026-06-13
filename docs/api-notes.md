# 浙大接口与依赖审计笔记（移植依据）

> 来源：通读 `docs/upstream/src/zju_assist.rs`、`controller.rs`、`utils/common.rs`、`model.rs`、`lib.rs`。
> 这是把原版 Tauri/Rust 代码逆向整理成的接口规格，**rust-core 的移植以本文为准**。
> 凡是本文与训练记忆冲突的，以本文（即原版源码）为准。

---

## 1. 依赖审计三分类

### 1.1 直接复用（纯 Rust，与平台无关）
| 依赖 | 用途 |
|---|---|
| `serde` / `serde_json` | 数据模型 + 与 ArkTS 的 JSON 边界 |
| `tokio` (features=["rt-multi-thread","macros","fs","time","sync"]) | 异步运行时、并发下载。**不要用 "full"**，按需裁剪减小体积 |
| `regex` | 解析登录页 execution、classroom token |
| `num` (BigUint) | RSA modpow（登录加密） |
| `chrono` | 智云课堂按天枚举日期；时间戳 |
| `percent-encoding` | 解码下载文件名、classroom cookie |
| `url` | 解析 URL path（智云回放鉴权签名） |
| `rand` | 智云搜索 randomKey、回放鉴权 |
| `md5` | 智云回放 `t=` 鉴权签名 |
| `futures` | `bytes_stream` 的 `try_next` |
| `miniz_oxide` | PPT→PDF 时 PNG zlib 压缩 |
| `image` | 校验/解码 PPT 图片，PDF 嵌图 |
| `pdf-writer` | PPT 图片合成 PDF |
| `log` | 日志（鸿蒙侧用 hilog，见 §1.4） |
| `thiserror` | **新增**，定义 `ZlaError` 统一错误，napi 边界转 `napi::Error` |

### 1.2 需替换
| 原依赖 | 替换方案 |
|---|---|
| `reqwest` (默认 native-tls) | `reqwest = { version="0.12", default-features=false, features=["rustls-tls","cookies","json","stream"] }`。**关键**：禁用默认 features 才能甩掉 openssl；ohos 目标必须全链路 rustls |
| `keyring` | **删除**，凭据移到 ArkTS 侧 Asset Store Kit（M3）。Rust 侧 `login(username, password)` 由调用方每次传入 |
| `tauri` / `tauri-plugin-*` | **删除**。`#[tauri::command]` → `#[napi]` 导出函数；`window.emit("download-progress", ...)` → `ThreadsafeFunction<String>` 回调（传 JSON 字符串）；`State<Arc<Mutex<ZjuAssist>>>` → 见 §1.3 状态管理 |
| `tauri_plugin_notification` | 删除，通知移到 ArkTS Notification Kit（M5） |
| `tauri_plugin_dialog` / `tauri_plugin_fs` | 删除，文件选择移到 ArkTS picker（M5） |
| `tauri_plugin_os` / `process` / `shell` / `updater` / `autostart` | 删除。OS 信息、打开文件、自启动等改由 ArkTS 处理或砍掉 |
| `security-framework` / `openssl(vendored)` / `block2` / `objc2*` | 删除（都是 macOS/非三大桌面平台的 keyring/TLS 兜底，ohos 用不上） |

### 1.3 状态管理（去 Tauri 化的核心改动）
原版用 Tauri 的 `app.manage()` 管理三个全局 State：
- `Arc<Mutex<ZjuAssist>>`（登录会话 + cookie jar）
- `Arc<Mutex<Config>>`（配置）→ **移到 ArkTS Preferences，Rust 不再持有**
- `DashMap<String, Arc<AtomicBool>>`（每个下载任务的取消标志）

移植方案：在 `lib.rs` 用 `once_cell::sync::Lazy<tokio::sync::Mutex<ZjuAssist>>`（或 `OnceLock`）持有**全局单例 ZjuAssist**，
以及 `Lazy<DashMap<String, Arc<AtomicBool>>>` 持有下载取消标志。
ArkTS 侧只调用导出函数，不感知这些全局状态。`Config` 整体下放到 ArkTS（Preferences），
Rust 下载函数所需的 `save_path`、`max_concurrent_tasks`、`to_pdf` 等由 ArkTS 在调用时通过 JSON 参数传入。

### 1.4 日志
原版 `tauri_plugin_log`。鸿蒙侧：Rust 用 `log` crate + 一个把 `log` 转发到 OHOS hilog 的 logger
（可用 `hilog_rust`/`ohos-hilog`，或简单起见 napi 边界把关键信息以返回值/事件回传 ArkTS，由 ArkTS `hilog.info`）。
M1 先用 `println!`/`eprintln!`（ohrs 默认会进 hilog 的 stdout）跑通即可。

---

## 2. zjuam CAS 登录流程（`zju_assist.rs::login`）

**前置**：一个带 cookie jar 的 reqwest Client（cookie_provider = `Arc<Jar>`）。
原版还有"代理优先/直连优先"双 Client 竞速重试（`ZjuRequestBuilder`，6 次重试，proxy/no_proxy 交替）——
**移植时可保留**（对校园网/VPN 场景有用），ohos 侧 reqwest 同样支持 `.no_proxy()`。

时序：
1. `GET https://zjuam.zju.edu.cn/cas/login`
   - 响应 HTML 必须含「统一身份认证平台」字样，否则 logout 重试一次，仍无则 `Login failed`。
   - 用正则从 HTML 抓 `execution`：
     `<input type="hidden" name="execution" value="(.*?)" />`
2. `GET https://zjuam.zju.edu.cn/cas/v2/getPubKey`
   - JSON 响应：`{ "modulus": "<hex>", "exponent": "<hex>" }`
3. **RSA 加密密码**（无填充，见 §6）：`rsapwd = rsa_no_padding(password, modulus, exponent)`
4. `POST https://zjuam.zju.edu.cn/cas/login`，form 表单：
   ```
   username = <学号>
   password = <rsapwd 十六进制串>
   execution = <步骤1抓到的>
   _eventId = submit
   authcode =            (空)
   ```
   - 若响应仍含「统一身份认证平台」→ 账号或密码错误。
5. 登录成功后，**预热各子系统的 SSO cookie**（顺序请求，拿各站点 cookie）：
   - `GET https://courses.zju.edu.cn/user/courses`            （学在浙大）
   - `GET https://tgmedia.cmc.zju.edu.cn/index.php?r=auth/login&auType=cmc&tenant_code=112&forward=https%3A%2F%2Fclassroom.zju.edu.cn%2F`  （智云课堂）
   - `POST https://zjuam.zju.edu.cn/cas/login?service=https://zdbk.zju.edu.cn/jwglxt/xtgl/login_ssologin.html`  （教务网 zdbk）
6. 置 `have_login = true`，保存 `username`/`password`（供 relogin / get_score 用 `su=username`）。

`logout`：丢弃 jar（`Arc::new(Jar::default())`），清空登录态。
`relogin`：保存旧凭据与 jar → logout → login；失败则回滚（恢复旧 jar 和登录态）。

User-Agent 固定：`Mozilla/5.0 (X11; Linux x86_64; rv:88.0) Gecko/20100101 Firefox/88.0`

---

## 3. 学在浙大（courses.zju.edu.cn）

> 全部需登录态。响应都是 JSON，原版用 `serde_json::Value` 透传给前端（不强类型化）。
> 移植建议：Rust 仍透传 `Value`，napi 边界 `serde_json::to_string` 成字符串给 ArkTS。

| 函数 | 方法/URL | 取值 |
|---|---|---|
| `get_courses` | `GET /api/my-courses?conditions={...}&fields={...}&page=N&page_size=100&showScorePassedStatus=false` | 累加 `json["courses"]`，按 `json["pages"]` 翻页 |
| `get_academic_year_list` | `GET /api/my-academic-years?fields=id,name,sort,is_active` | `json["academic_years"]` |
| `get_semester_list` | `GET /api/my-semesters?` | `json["semesters"]` |
| `get_activities_uploads` | `GET /api/courses/{course_id}/activities` | 遍历 `activities[]`，收集每个 `activity["uploads"][]` |
| `get_homework_uploads` | `GET /api/courses/{course_id}/homework-activities?conditions={...}&page=N&page_size=20` | 遍历 `homework_activities[]` 的 `uploads[]`，按 pages 翻页 |
| `get_todo_list` | `GET /api/todos?no-intercept=true` | `json["todo_list"]` |

**conditions（get_courses）原文**（URL 已编码，解码后）：
`{"status":["ongoing","notStarted"],"keyword":"","classify_type":"recently_started","display_studio_list":false}`
**fields（get_courses）**：见 `zju_assist.rs:356` 一长串，移植时**整串原样照抄**，不要手改。

### 下载课件（upload）
- 优先：`GET /api/uploads/reference/{reference_id}/blob`
- 若上面非 2xx（不允许下载）→ 回退 `GET /api/uploads/{id}/blob`（预览）
- `get_uploads_response`：上面两步包一层最多 5 次指数退避重试（100→200→...ms），返回成功的 `Response`。
- 真实文件名可能在重定向后 URL 的 `name=` 参数里（percent-decode）。

`Upload` 模型字段：`id, reference_id, file_name, course_name, path, size`。
`path` = `save_path / course_name`（course_name 把 `/` 替换成 `-`）。实际保存路径 = `path / file_name`。
**增量同步**（sync_upload）：若目标文件已存在且大小 == `content_length` 则跳过。

---

## 4. 智云课堂（classroom.zju.edu.cn / cmc / yjapi）

**token**：登录后 `classroom.zju.edu.cn` 域的 cookie 里 PHP 序列化串中藏着 `_token`，
正则：`\{i:\d+;s:\d+:"_token";i:\d+;s:\d+:"(.+?)";\}`（先对 cookie 值 percent-decode）。
取不到就 relogin。需要 token 的接口在请求头加 `Authorization: Bearer <token>`。

| 函数 | 方法/URL | 说明 |
|---|---|---|
| `get_month_subs(month)` | `GET /courseapi/v2/course-live/get-my-course-month?month=YYYY-MM`（需 Bearer） | 遍历 `list[].course[]`，每个 course 取 `id,title,sub_id,sub_title,realname` |
| `get_range_subs(start,end)` | 按天枚举 `GET /courseapi/v2/course-live/get-my-course-day?day=YYYY-MM-DD`（需 Bearer） | `list` 是对象，遍历 values 的 `course[]` |
| `search_courses(name,teacher)` | 先 `GET /userapi/v1/infosimple` 拿 `params.account`/`params.id`；再 `GET /pptnote/v1/searchlist?...&randomKey=<rand>`（需 Bearer） | code!=0 报错；按 `total.total` 翻页累加 `total.list` |
| `get_course_subs(course_id)` | 先 infosimple 拿 account；再 `GET https://yjapi.cmc.zju.edu.cn/courseapi/v3/multi-search/get-course-detail?course_id=&student=<account>` | 解析 `data.sub_list`（年→月→周→sub[] 四层嵌套），取 `id,sub_title,lecturer_name` |

字段说明：course 里 `id`/`sub_id` 是字符串需 `.parse::<i64>()`；`title`/`sub_title` 把 `/` 替换 `_`。

### PPT
- `get_ppt_urls(course_id, sub_id)`：`GET /pptnote/v1/schedule/search-ppt?course_id=&sub_id=&page=N&per_page=100`
  - 每条 `list[i]["content"]` 是 JSON 字符串，再解析取 `content["pptimgurl"]`。
  - 按 `total` 翻页；若某页数量不符做 5 次重试（page 回退）。
- `download_ppt_image(url, path)`：GET 图片，`image::guess_format` 校验非空且是合法图片，5 次指数退避；
  文件名取 URL 最后一段（若 path 无扩展名则拼接）。
- **PPT→PDF**：`utils::images_to_pdf(image_paths, pdf_path)`（见 `utils/common.rs`，pdf-writer 实现；
  JPEG 走 DctDecode 原样嵌入，PNG 走 FlateDecode + 可选 alpha s_mask）。

### 回放（playback）
- `get_playback_response(course_id, sub_id)`：
  1. `GET /courseapi/v3/portal-home-setting/get-sub-info?course_id=&sub_id=` → `data.content.save_playback.contents` 是视频 URL
  2. `GET /userapi/v1/infosimple` → `params.id` / `params.tenant_id` / `params.phone`
  3. **鉴权签名** `get_auth_play_url`（见 §6.2）拼出带 `t=` 的 URL，GET 拿视频流响应。

### 字幕（subtitle）
- `get_subtitle(sub_id)`：`GET https://yjapi.cmc.zju.edu.cn/courseapi/v3/web-socket/search-trans-result?sub_id=&format=json`
  - 响应 `{ code, list:[{ all_content:[{BeginSec,EndSec,Text,TransText}] }] }`，code!=0 报错。
  - 保存格式见 `utils::save_subtitle`（srt/md/txt × zh/en/mixed，可带时间戳）。

---

## 5. 教务网 zdbk（成绩/评教，可选/低优先级）

> 这部分依赖 `su=<username>`，且响应可能要 relogin 重试。第一版可后置。

| 函数 | 方法/URL |
|---|---|
| `check_evaluation_done` | `POST /jwglxt/xtgl/index_cxMyCosJxpj.html?gnmkdm=N5083&su=<user>` → `json.result == "1"` |
| `get_score` | `POST /jwglxt/cxdy/xscjcx_cxXscjIndex.html?doType=query&gnmkdm=N508301&su=<user>`，form 见 `zju_assist.rs:965`，取 `json.items[]` |

成绩提醒原版依赖常驻后台轮询 —— 鸿蒙后台限制严格，**第一版降级为"打开应用时检查"**。

---

## 6. 加密/签名细节（必须 1:1 复刻）

### 6.1 RSA 无填充（登录密码）`utils::rsa_no_padding`
```
m = BigUint(modulus, base=16)
e = BigUint(exponent, base=16)
input = BigUint::from_bytes_be(password.as_bytes())   // 明文密码字节当大整数
crypt = input.modpow(e, m)                              // 裸 RSA，无 PKCS#1 padding
result = crypt.to_bytes_be() 每字节格式化为 "%02x" 拼接   // 十六进制小写串
```
注意：是对**整个密码字节串**做一次 modpow，不分块、不补位。直接照搬 `num::BigUint`。

### 6.2 智云回放 `t=` 签名 `get_auth_play_url(url, id, tenant_id, phone)`
```
timestamp = 当前 Unix 秒
reverse_phone = phone 字符串反转
resource_url = Url::parse(url).path()    // 只取 path 部分
key = format!("{id}-{timestamp}-{md5_hex}")
   其中 md5_hex = md5(resource_url + id + tenant_id + reverse_phone + timestamp) 的十六进制
拼接：url 含 '?' 则 "{url}&t={key}"，否则 "{url}?t={key}"
```

---

## 7. 下载器与进度上报（`controller.rs::start_download_upload` 等）

原版用 `window.emit("download-progress", Progress{...})` 上报。**移植为 `ThreadsafeFunction`**：
ArkTS 传入一个回调，Rust 每次进度调用它，传一个 JSON 字符串（`Progress` 序列化）。

`Progress` 字段：`{ id, status, file_name, downloaded_size, total_size, msg }`
`status` 取值：`"downloading" | "done" | "failed" | "canceled"`（msg 是中文提示）。

下载单文件流程（`start_download_upload`）：
1. 建 `AtomicBool(true)` 存进全局 DashMap[id]（取消标志）。
2. `get_uploads_response(upload.id, upload.reference_id)`；非 2xx → 移除标志、报"下载失败"。
3. `create_dir_all(upload.path)`；`content_length = res.content_length().unwrap_or(upload.size)`。
4. 从重定向 URL 的 `name=` 参数解出真实文件名（percent-decode）。
5. sync_upload 且文件已存在且大小匹配 → 直接发 `done`，跳过。
6. `bytes_stream()` 流式写入，每个 chunk：
   - 先检查取消标志，false → 发 `canceled`、删半成品文件、return。
   - 累加 `current_size`，写文件，发 `downloading` 进度。
   - 任何错误 → 发 `failed`、删半成品文件、break。
7. 结束发 `done`（downloaded=total=content_length）。

**并发控制**：原版前端按 `max_concurrent_tasks` 控制同时发起多少个 `start_download_upload`。
移植时建议在 Rust 侧用 `tokio::sync::Semaphore`（permits=max_concurrent_tasks）做批量下载入口，
或保持"ArkTS 控并发、Rust 管单任务"的分工（更贴近原版，推荐）。

`cancel_download(id)`：把 DashMap[id] 的 AtomicBool 置 false。

PPT 批量下载（`start_download_ppts`）/回放下载（`start_download_playback`）逻辑更长（controller.rs 1136-1900），
移植优先级：upload 下载 > PPT→PDF > 回放。回放体积大、鉴权复杂，可放最后。

---

## 8. 移植后导出给 ArkTS 的 NAPI 函数（建议签名）

> 全部 `async`（除纯本地计算），入出参用 String(JSON)。错误用 `napi::Result`。

```
// 会话
login(username: String, password: String) -> Promise<void>
logout() -> void
is_login() -> bool
test_connection() -> Promise<void>

// 学在浙大
get_courses() -> Promise<String/*JSON array*/>
get_activities_uploads(course_id: i64) -> Promise<String>
get_homework_uploads(course_id: i64) -> Promise<String>
get_uploads_list(courses_json: String, sync_upload: bool, save_path: String) -> Promise<String/*Upload[]*/>
get_todo_list() -> Promise<String>

// 下载（progress 是 ArkTS 回调，收 JSON 字符串）
start_download_upload(id: String, upload_json: String, sync_upload: bool,
                      progress: ThreadsafeFunction<String>) -> Promise<void>
cancel_download(id: String) -> void

// 智云课堂
get_month_subs(month: String) -> Promise<String>
get_range_subs(start: String, end: String) -> Promise<String>
search_courses(name: String, teacher: String) -> Promise<String>
get_course_subs(course_id: i64) -> Promise<String>
get_sub_ppt_urls(course_id: i64, sub_id: i64) -> Promise<String>
start_download_ppts(..., progress: ThreadsafeFunction<String>) -> Promise<void>

// 教务网（可选）
get_score() -> Promise<String>
check_evaluation_done() -> Promise<bool>

// 本地工具
images_to_pdf(image_paths_json: String, pdf_path: String) -> Promise<void>
export_todo_ics(todo_list_json: String, ics_path: String) -> Promise<void>
```

> i64 在 napi 里对应 ArkTS `number`/`bigint`，注意精度：浙大的 id 可能超过 2^53。
> **建议 napi 边界统一用 String 传 id**（ArkTS 侧也用 string 存 id），避免大整数精度丢失。
> 这是与原版（Tauri 用 serde 直接传 number）的一个**有意偏离**，需在 ArkTS model 里对应。
