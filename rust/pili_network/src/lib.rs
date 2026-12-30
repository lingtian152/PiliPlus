//! 可被播放器、下载器及其他原生模块复用的异步网络核心。
//! 统一导出 HTTP 客户端、进程级 runtime、请求/响应结构和账号上下文。

mod client;
mod client_pool;
mod error;
mod runtime;
mod request;
mod response;
mod account;

pub use client::{ClientBuilder, NetworkClient};
pub use client_pool::shared_client;
pub use error::{PiliError, Result};
pub use runtime::{initialize, shared_runtime};
pub use account::AccountContext;
pub use request::{Request, RequestOptions};
pub use response::Response;

