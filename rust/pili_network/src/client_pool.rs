//! 进程级 HTTP 客户端池。所有网络请求共享同一个客户端和连接池，
//! 避免重复创建连接池；客户端在进程生命周期内保持存活。

use std::sync::OnceLock;

use crate::{ClientBuilder, NetworkClient, Result};

/// 延迟初始化的全局客户端；初始化成功或失败的结果都会缓存。
static CLIENT: OnceLock<std::result::Result<NetworkClient, String>> = OnceLock::new();

/// Return the process-wide client so callers share a connection pool.
pub fn shared_client() -> Result<&'static NetworkClient> {
    match CLIENT.get_or_init(|| {
        ClientBuilder::default()
            .build()
            .map_err(|error| error.to_string())
    }) {
        Ok(client) => Ok(client),
        Err(error) => Err(crate::PiliError::ClientInit(error.clone())),
    }
}
