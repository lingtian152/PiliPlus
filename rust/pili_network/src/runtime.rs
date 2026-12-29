use std::sync::OnceLock;

use tokio::runtime::Runtime;

use crate::{shared_client, PiliError, Result};

static RUNTIME: OnceLock<std::result::Result<Runtime, String>> = OnceLock::new();

/// Get the one Tokio runtime shared by native entry points and services.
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
