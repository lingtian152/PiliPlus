//! Shared C-ABI helpers.
//!
//! Every JSON FFI endpoint uses this adapter so null pointers, invalid UTF-8,
//! Rust panics and operation errors are converted consistently to JSON.

use std::{
    ffi::{c_char, CStr, CString},
    panic::{catch_unwind, AssertUnwindSafe},
};

use serde_json::{json, Value};

/// Read one UTF-8 JSON string, run the operation, and return an owned C string.
///
/// The caller must release the returned pointer with the library's string-free
/// function. The input pointer must be null or a valid NUL-terminated UTF-8
/// string for the duration of this call.
///
/// # Safety
/// A non-null `input` must point to a readable, NUL-terminated byte string
/// that remains valid for the duration of this call.
pub(crate) unsafe fn ffi_json<F>(
    input: *const c_char,
    null_error: &str,
    operation: F,
) -> *mut c_char
where
    F: FnOnce(&str) -> Result<Value, String>,
{
    let result = catch_unwind(AssertUnwindSafe(|| {
        if input.is_null() {
            return json!({"error": null_error}).to_string();
        }

        // SAFETY: the C caller guarantees a readable, NUL-terminated string.
        let input = match unsafe { CStr::from_ptr(input) }.to_str() {
            Ok(input) => input,
            Err(error) => {
                return json!({"error": format!("input is not UTF-8: {error}")}).to_string()
            }
        };

        match operation(input) {
            Ok(value) => value.to_string(),
            Err(error) => json!({"error": error}).to_string(),
        }
    }))
    .unwrap_or_else(|_| json!({"error": "Rust HTTP engine operation panicked"}).to_string());

    CString::new(result)
        .unwrap_or_else(|_| CString::new("{\"error\":\"invalid response string\"}").unwrap())
        .into_raw()
}
