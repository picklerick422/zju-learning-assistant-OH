//! 统一错误类型。核心逻辑只依赖 `ZlaError`（与 napi 无关），
//! 仅在 `lib.rs` 的 napi 边界处把它转成 `napi::Error`（见该文件的 From 实现）。

use thiserror::Error;

pub type Result<T> = std::result::Result<T, ZlaError>;

#[derive(Error, Debug)]
pub enum ZlaError {
    #[error("未登录")]
    NotLogin,

    #[error("登录失败：{0}")]
    LoginFailed(String),

    #[error("网络请求失败：{0}")]
    Network(#[from] reqwest::Error),

    #[error("IO 错误：{0}")]
    Io(#[from] std::io::Error),

    #[error("JSON 解析失败：{0}")]
    Json(#[from] serde_json::Error),

    #[error("接口响应格式异常：{0}")]
    Unexpected(String),

    #[error("{0}")]
    Other(String),
}

impl ZlaError {
    pub fn unexpected(msg: impl Into<String>) -> Self {
        ZlaError::Unexpected(msg.into())
    }
    pub fn other(msg: impl Into<String>) -> Self {
        ZlaError::Other(msg.into())
    }
}
