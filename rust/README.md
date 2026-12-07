# Rust networking core

PiliPlus is migrating its HTTP transport in stages. The existing Dart/Dio stack
remains the production transport; the FFI adapter added in this milestone is a
low-level integration point and is not enabled for application requests yet.

## HTTP engine

`http_engine/` provides a Rust library built on Tokio and reqwest:

- Reuses a process-wide connection pool.
- Supports HTTP/1.1 and HTTP/2, redirects, request headers and query parameters.
- Supports JSON request bodies and per-request timeouts.
- Uses rustls instead of relying on a platform OpenSSL installation.
- Returns response headers, status and the response body encoded as base64.
- Exposes a small C ABI for Dart FFI.

The C ABI is:

- `pili_http_request(const char *request_json) -> char *`
- `pili_http_string_free(char *value)`

Request JSON:

```json
{
  "method": "GET",
  "url": "https://example.com/api",
  "headers": {"accept": "application/json"},
  "query": {"page": 1},
  "body": null,
  "timeout_ms": 30000
}
```

The response is JSON with `status`, `url`, `headers` and `body_base64`.
Errors are returned as an object containing `error`.

## Dart FFI adapter

`lib/http/rust_http_engine.dart` provides a low-level Dart adapter:

- Loads the Rust C ABI from a platform dynamic library (or the process image
  on Apple platforms, where static linking can be used).
- Marshals request/response JSON and preserves binary response bodies.
- Frees both input and Rust-owned output buffers.
- Runs the synchronous native call on a worker isolate to avoid blocking the UI.

Example:

```dart
final response = await RustHttpEngine.request(
  method: 'GET',
  url: 'https://example.com/api',
  headers: const {'accept': 'application/json'},
);
```

`RustHttpEngine.isAvailable` can be used to check whether the native library
and both exported symbols are present. The adapter is intentionally not wired
into `Request` or Dio in this milestone.

## Build and test the core

From `rust/http_engine`:

```sh
cargo test
cargo build --release
```

The crate produces a `cdylib` as well as an `rlib`. The app build still needs
target-specific Rust artifacts and packaging before the adapter can load on
Android, iOS, macOS, Linux and Windows. This repository change does not claim
that those native libraries are already bundled.

## Migration boundary

Do not remove Dio yet. The current Dart request layer also owns account
interceptors, Cookie state, retry policy, response decompression, proxy
settings, cancellation and download handling. Those behaviors need explicit
Rust equivalents and integration tests before individual request categories
are migrated. Media playback requests issued internally by mpv are separate
from the Dart API request layer.
