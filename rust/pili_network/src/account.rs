use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

/// Credentials and request identity for one account.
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
