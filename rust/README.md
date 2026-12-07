# Rust networking core

PiliPlus is still using its existing Dart/Dio networking stack. This directory
introduces the first isolated Rust HTTP-engine milestone; it does **not** switch
application traffic to Rust yet.

## HTTP engine

`http_engine/` provides a Rust library built on Tokio and reqwest:

- Reuses a process-wide connection pool.
- Supports HTTP/1.1 and HTTP/2, redirects, request headers and query parameters.
- Supports JSON request bodies and per-request timeouts.
- Uses rustls instead of relying on a platform OpenSSL installation.
- Returns response headers, status and the response body encoded as base64.
- Exposes a small C ABI so a later Dart FFI adapter can call it.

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

## Build and test the core

From this directory:

```sh
cargo test
cargo build --release
```

The resulting library is a `cdylib` as well as an `rlib`. Packaging it into
Android, iOS, macOS, Linux and Windows builds requires target-specific Rust
artifacts and Flutter-side FFI bindings; those are intentionally not wired into
the app in this first milestone.

## Migration boundary

Do not remove Dio yet. The current Dart request layer also owns account
interceptors, Cookie state, retry policy, response decompression, proxy
settings, cancellation and download handling. Those behaviors need explicit
Rust equivalents and integration tests before individual request categories
are migrated. Media playback requests issued internally by mpv are separate
from the Dart API request layer.
