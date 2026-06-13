//! 下载器：单个课件的流式下载 + 进度上报 + 取消。napi 无关：
//! 进度通过传入的 `on_progress: Fn(Progress)` 回调上报，lib.rs 把它桥接到 ThreadsafeFunction。
//! 移植自 docs/upstream/src/controller.rs::start_download_upload。

use crate::error::{Result, ZlaError};
use crate::model::{Progress, Upload};
use crate::zju_assist::ZjuAssist;
use dashmap::DashMap;
use futures::TryStreamExt;
use once_cell::sync::Lazy;
use percent_encoding::percent_decode_str;
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use tokio::io::AsyncWriteExt;

/// 全局下载取消标志：id -> (true=下载中, false=已请求取消)。
static CANCEL_FLAGS: Lazy<DashMap<String, Arc<AtomicBool>>> = Lazy::new(DashMap::new);

/// 请求取消某个下载任务。
pub fn cancel_download(id: &str) {
    if let Some(flag) = CANCEL_FLAGS.get(id) {
        flag.store(false, Ordering::SeqCst);
    }
}

/// 从重定向后的 URL 的 `name=` 参数解析真实文件名。
fn filename_from_url(url: &str, fallback: &str) -> String {
    if let Some(start) = url.find("name=") {
        let start = start + 5;
        let rest = &url[start..];
        let end = rest.find('&').unwrap_or(rest.len());
        return percent_decode_str(&rest[..end])
            .decode_utf8_lossy()
            .to_string();
    }
    fallback.to_string()
}

/// 下载单个课件文件，全程通过 `on_progress` 上报进度。
/// 与原版一致：失败/取消会清理半成品文件。
///
/// `on_progress` 会被多次调用；它应当是廉价的（lib.rs 里就是 call ThreadsafeFunction）。
pub async fn download_upload<F>(
    zju: ZjuAssist,
    id: String,
    upload: Upload,
    sync_upload: bool,
    on_progress: F,
) -> Result<()>
where
    F: Fn(Progress) + Send + 'static,
{
    let flag = Arc::new(AtomicBool::new(true));
    CANCEL_FLAGS.insert(id.clone(), flag.clone());

    // 确保结束时清理取消标志
    let _guard = CancelGuard(id.clone());

    let res = match zju.get_uploads_response(upload.id, upload.reference_id).await {
        Ok(r) => r,
        Err(e) => {
            on_progress(Progress::new(&id, "failed", &upload.file_name, 0, 0, "下载失败"));
            return Err(e);
        }
    };
    if !res.status().is_success() {
        on_progress(Progress::new(&id, "failed", &upload.file_name, 0, 0, "下载失败"));
        return Err(ZlaError::other("下载失败：响应状态非 2xx"));
    }

    std::fs::create_dir_all(Path::new(&upload.path))?;
    let content_length = res.content_length().unwrap_or(upload.size);
    let file_name = filename_from_url(res.url().as_str(), &upload.file_name);
    let filepath = Path::new(&upload.path).join(&file_name);

    // 增量同步：已存在且大小匹配 → 跳过
    if sync_upload {
        if let Ok(meta) = std::fs::metadata(&filepath) {
            if meta.len() == content_length {
                on_progress(Progress::new(
                    &id, "done", &file_name, content_length, content_length, "下载完成",
                ));
                return Ok(());
            }
        }
    }

    let mut file = tokio::fs::File::create(&filepath).await?;
    let mut current: u64 = 0;
    let mut stream = res.bytes_stream();

    loop {
        // 取消检查
        if !flag.load(Ordering::SeqCst) {
            on_progress(Progress::new(
                &id, "canceled", &file_name, current, content_length, "已取消",
            ));
            let _ = tokio::fs::remove_file(&filepath).await;
            return Ok(());
        }

        let chunk = match stream.try_next().await {
            Ok(Some(c)) => c,
            Ok(None) => break,
            Err(e) => {
                on_progress(Progress::new(
                    &id, "failed", &file_name, current, content_length, "下载失败",
                ));
                let _ = tokio::fs::remove_file(&filepath).await;
                return Err(ZlaError::from(e));
            }
        };

        current += chunk.len() as u64;
        if let Err(e) = file.write_all(&chunk).await {
            on_progress(Progress::new(
                &id, "failed", &file_name, current, content_length, "写入文件失败",
            ));
            let _ = tokio::fs::remove_file(&filepath).await;
            return Err(ZlaError::from(e));
        }
        on_progress(Progress::new(
            &id, "downloading", &file_name, current, content_length, "",
        ));
    }

    let _ = file.flush().await;
    on_progress(Progress::new(
        &id, "done", &file_name, content_length, content_length, "下载完成",
    ));
    Ok(())
}

/// 任务结束时从全局表移除取消标志。
struct CancelGuard(String);
impl Drop for CancelGuard {
    fn drop(&mut self) {
        CANCEL_FLAGS.remove(&self.0);
    }
}
