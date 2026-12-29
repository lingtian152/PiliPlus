//! Tokio 异步运行时管理。Rust 原生入口共用一个 runtime，
//! 避免每次请求都创建线程池；它是进程级资源，不随单个页面销毁。

use std::sync::OnceLock;

use tokio::runtime::Runtime;

use crate::{shared_client, PiliError, Result};

/// 全进程共享的 Tokio runtime。OnceLock 保证只初始化一次。
static RUNTIME: OnceLock<std::result::Result<Runtime, String>> = OnceLock::new();

/// Get the one Tokio runtime shared by native entry points and services.
/// 获取共享 runtime；首次调用时创建多线程运行时，后续调用复用同一个实例。
pub fn shared_runtime() -> Result<&'static Runtime> {
    match RUNTIME.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .max_blocking_threads(8)
            .enable_all()
            .build()
            .map_err(|error| error.to_string())
    }) {
        Ok(runtime) => Ok(runtime),
        Err(error) => Err(PiliError::Runtime(error.clone())),
    }
}

/// Initialize shared runtime and the default HTTP client.
pub fn initialize() -> Result<()> {
    shared_runtime()?;
    shared_client()?;
    Ok(())
}
