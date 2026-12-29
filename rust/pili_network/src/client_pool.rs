use std::sync::OnceLock;

use crate::{ClientBuilder, NetworkClient, Result};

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
