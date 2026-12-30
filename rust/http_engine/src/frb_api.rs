//! Flutter Rust Bridge 的入口文件。
//! Dart 通过生成的桥接代码调用这里公开的 Rust 函数；不要把页面/UI 逻辑放在这里。

use flutter_rust_bridge::frb;
use pili_network::AccountContext;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct CoreStatus {
    pub ready: bool,
    pub version: String,
}

/// Initialize shared native services when FRB starts.
#[frb(init)]
/// Flutter Rust Bridge 初始化回调：预热共享网络 runtime 和 HTTP 客户端。
/// 这是进程级初始化，不是播放器或页面级初始化。
pub fn initialize_core() {
    pili_network::initialize().expect("PiliPlus Rust Core initialization failed");
}

/// Async smoke-test operation used by Flutter during core rollout.
pub async fn core_status() -> Result<CoreStatus, String> {
    pili_network::initialize().map_err(|error| error.to_string())?;
    Ok(CoreStatus {
        ready: true,
        version: env!("CARGO_PKG_VERSION").to_owned(),
    })
}

/// Round-trip an account context while the account service is being migrated.
pub async fn inspect_account_context(context: AccountContext) -> AccountContext {
    context
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn core_status_initializes_shared_services() {
        let status = core_status().await.unwrap();
        assert!(status.ready);
        assert!(!status.version.is_empty());
    }
}
