//! 数据模型。与 ArkTS 的边界统一用 JSON 字符串（serde），不直接传结构体。
//!
//! 注意：浙大的 id 可能超过 2^53，napi `number` 会丢精度。
//! 因此**对外（ArkTS）统一用 String 传 id**；Rust 内部仍用 i64 计算。
//! 详见 docs/api-notes.md §8。

use serde::{Deserialize, Serialize};

/// 一个可下载的课件文件。对应原版 model.rs::Upload。
/// id / reference_id 在 JSON 里以字符串形式与 ArkTS 交换（见 helper）。
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Upload {
    pub id: i64,
    pub reference_id: i64,
    pub file_name: String,
    pub course_name: String,
    /// 实际保存路径 = path + "/" + file_name
    pub path: String,
    #[serde(default)]
    pub size: u64,
}

/// 下载进度事件。通过 ThreadsafeFunction 以 JSON 字符串回传 ArkTS。
/// status: "downloading" | "done" | "failed" | "canceled"
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Progress {
    pub id: String,
    pub status: String,
    pub file_name: String,
    pub downloaded_size: u64,
    pub total_size: u64,
    #[serde(default)]
    pub msg: String,
}

impl Progress {
    pub fn new(id: &str, status: &str, file_name: &str, downloaded: u64, total: u64, msg: &str) -> Self {
        Self {
            id: id.to_string(),
            status: status.to_string(),
            file_name: file_name.to_string(),
            downloaded_size: downloaded,
            total_size: total,
            msg: msg.to_string(),
        }
    }
    pub fn to_json(&self) -> String {
        serde_json::to_string(self).unwrap_or_else(|_| "{}".to_string())
    }
}

/// 智云课堂的一节课（直播/回放/PPT 的载体）。对应原版 model.rs::Subject。
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Subject {
    pub course_id: i64,
    pub sub_id: i64,
    pub course_name: String,
    pub sub_name: String,
    pub lecturer_name: String,
    /// 实际保存路径 = path + "/" + sub_name
    pub path: String,
    #[serde(default)]
    pub ppt_image_urls: Vec<String>,
}

/// 智云课堂字幕的一条内容。对应原版 zju_assist.rs::SubtitleContent。
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SubtitleContent {
    #[serde(rename = "BeginSec")]
    pub begin_sec: u64,
    #[serde(rename = "EndSec")]
    pub end_sec: u64,
    #[serde(rename = "Text")]
    pub text: String,
    #[serde(rename = "TransText")]
    pub trans_text: String,
}

/// 字幕保存选项。原版属于 Config，这里独立出来由 ArkTS 在调用时传入。
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SubtitleOptions {
    /// "zh" | "en" | "mixed"，可多选
    pub languages: Vec<String>,
    /// "srt" | "md" | "txt"
    pub format: String,
    pub with_timestamps: bool,
}

impl Default for SubtitleOptions {
    fn default() -> Self {
        Self {
            languages: vec!["zh".to_string()],
            format: "srt".to_string(),
            with_timestamps: true,
        }
    }
}
