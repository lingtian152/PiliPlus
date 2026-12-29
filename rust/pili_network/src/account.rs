//! 账号请求上下文的数据结构。当前仅定义 Rust 网络层可接收的账号标识、Cookie 和 token；
//! CookieJar 的持久化及账号切换仍由 Flutter 侧负责，尚未整体迁移。

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

/// 单个账号发起网络请求时需要的身份信息。Rust 网络层不负责把这些凭据写入磁盘。
#[derive(Clone, Default, Deserialize, Serialize)]
pub struct AccountContext {
    pub account_id: String,
    #[serde(default)]
    pub cookies: BTreeMap<String, String>,
    #[serde(default)]
    pub access_token: Option<String>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_context_has_no_account_credentials() {
        let context = AccountContext::default();
        assert!(context.account_id.is_empty());
        assert!(context.cookies.is_empty());
        assert!(context.access_token.is_none());
    }
}
