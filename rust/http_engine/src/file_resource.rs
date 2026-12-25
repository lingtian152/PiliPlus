use std::{
    ffi::{c_char, CStr},
    fs::{self, File, OpenOptions},
    io::{BufWriter, Write},
    panic::{catch_unwind, AssertUnwindSafe},
    path::Path,
    ptr,
};

const WRITER_BUFFER_BYTES: usize = 64 * 1024;

/// Open a Rust-owned file writer. `append` preserves an existing partial file.
/// Returns null on invalid input, I/O failure, or panic.
///
/// # Safety
/// `path` must point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn pili_file_writer_open(
    path: *const c_char,
    append: i32,
) -> *mut BufWriter<File> {
    catch_unwind(AssertUnwindSafe(|| {
        if path.is_null() {
            return ptr::null_mut();
        }
        // SAFETY: the caller guarantees a valid NUL-terminated UTF-8 string.
        let Ok(path) = unsafe { CStr::from_ptr(path) }.to_str() else {
            return ptr::null_mut();
        };
        let path = Path::new(path);
        if let Some(parent) = path.parent().filter(|parent| !parent.as_os_str().is_empty()) {
            if fs::create_dir_all(parent).is_err() {
                return ptr::null_mut();
            }
        }
        let append = append != 0;
        let result = OpenOptions::new()
            .create(true)
            .write(true)
            .append(append)
            .truncate(!append)
            .open(path);
        match result {
            Ok(file) => Box::into_raw(Box::new(BufWriter::with_capacity(
                WRITER_BUFFER_BYTES,
                file,
            ))),
            Err(_) => ptr::null_mut(),
        }
    }))
    .unwrap_or(ptr::null_mut())
}

/// Append one chunk to a Rust-owned writer; returns 0 on success and -1 on error.
///
/// # Safety
/// `writer` must come from `pili_file_writer_open` and remain open. `data` must
/// point to `len` readable bytes for the duration of the call.
#[no_mangle]
pub unsafe extern "C" fn pili_file_writer_write(
    writer: *mut BufWriter<File>,
    data: *const u8,
    len: usize,
) -> i32 {
    catch_unwind(AssertUnwindSafe(|| {
        if writer.is_null() || (data.is_null() && len != 0) {
            return -1;
        }
        if len == 0 {
            return 0;
        }
        // SAFETY: pointer validity is part of the C ABI contract above.
        let bytes = unsafe { std::slice::from_raw_parts(data, len) };
        // SAFETY: writer is a live Box<BufWriter<File>> created by the open function.
        match unsafe { &mut *writer }.write_all(bytes) {
            Ok(()) => 0,
            Err(_) => -1,
        }
    }))
    .unwrap_or(-1)
}

/// Flush and release a Rust-owned writer; returns 0 on success and -1 on error.
///
/// # Safety
/// `writer` must be null or a live pointer returned by `pili_file_writer_open`.
#[no_mangle]
pub unsafe extern "C" fn pili_file_writer_close(writer: *mut BufWriter<File>) -> i32 {
    if writer.is_null() {
        return 0;
    }
    catch_unwind(AssertUnwindSafe(|| {
        // SAFETY: caller transfers ownership exactly once to this close call.
        let mut file = unsafe { Box::from_raw(writer) };
        match file.flush() {
            Ok(()) => 0,
            Err(_) => -1,
        }
    }))
    .unwrap_or(-1)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;
    use std::fs;

    #[test]
    fn writes_and_appends_through_the_ffi_writer() {
        let dir = std::env::temp_dir().join(format!("piliplus-writer-{}", uuid::Uuid::new_v4()));
        let path = dir.join("nested/file.bin");
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        let c_path = CString::new(path.to_str().unwrap()).unwrap();

        unsafe {
            let writer = pili_file_writer_open(c_path.as_ptr(), 0);
            assert!(!writer.is_null());
            assert_eq!(pili_file_writer_write(writer, b"hello".as_ptr(), 5), 0);
            assert_eq!(pili_file_writer_close(writer), 0);

            let writer = pili_file_writer_open(c_path.as_ptr(), 1);
            assert!(!writer.is_null());
            assert_eq!(pili_file_writer_write(writer, b" world".as_ptr(), 6), 0);
            assert_eq!(pili_file_writer_close(writer), 0);
        }

        assert_eq!(fs::read(&path).unwrap(), b"hello world");
        let _ = fs::remove_dir_all(dir);
    }
}
