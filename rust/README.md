# Rust networking core

## Phase 1: Rust Core and Flutter Rust Bridge

The Cargo workspace is rooted at `rust/`. `pili_network` owns the shared Tokio
runtime, the default HTTP client pool, common errors, and the initial
`AccountContext` DTO. The existing HTTP engine and new FRB API share those
services.

Flutter Rust Bridge 2.x bindings are generated from
`rust/http_engine/src/frb_api.rs` using the repository-level
`flutter_rust_bridge.yaml` configuration:

```sh
flutter_rust_bridge_codegen generate
```

The generated Dart API is written to `lib/src/rust`. `core_status` is the
initial async smoke-test operation. The existing C ABI remains available while
Flutter callers migrate to the generated FRB API.

Rust unit tests can be run with:

```sh
cargo test --workspace
```

PiliPlus migrates its HTTP transport in stages. General application API calls
still use Dart/Dio. The play URL request and media streaming proxy can use the
Rust FFI path when the native library is available; Dio/direct mpv paths remain
compatibility fallbacks.

## Source layout and module ownership

The repository keeps feature code close to its responsibility instead of
collecting unrelated helpers in one large folder:

- `lib/http/`: API endpoint modules, shared request configuration and the
  Rust transport facade. Reusable HTTP policies live in
  `request_headers.dart`; Rust response DTOs live in `rust/models.dart`.
- `lib/services/`: application services and lifecycle coordination.
  Download orchestration stays under `services/download/`; app shutdown is
  coordinated by `app_lifecycle_service.dart`.
- `lib/plugin/pl_player/`: player feature code. UI widgets, view models,
  playback utilities and data models are separated into their respective
  subdirectories; the controller remains the Flutter/platform integration
  point.
- `rust/http_engine/src/`: native playback, proxy, cache and file-resource
  modules. `ffi.rs` is the shared C-ABI JSON boundary; it normalizes pointer
  validation, UTF-8 decoding, panic handling and JSON error responses.
- `rust/pili_network/src/`: reusable networking primitives shared by native
  components, including the process-wide runtime, client pool, requests,
  responses and account request context.

When adding code, extend the closest existing feature module. Create a new
shared module only when at least two call sites genuinely share the same
policy or behavior; avoid moving platform-specific Flutter adapters into Rust
just to make the directory tree look uniform.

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
- `pili_http_video_url(const char *request_json) -> char *`
- `pili_http_proxy_start() -> char *`
- `pili_http_proxy_stop()`
- `pili_http_string_free(char *value)`
- `pili_danmaku_select_track(const char *layout_json) -> int`
- `pili_cache_measure(const char *request_json) -> char *`
- `pili_cache_clear(const char *request_json) -> char *`
- `pili_cache_janitor_start(const char *config_json) -> char *`
- `pili_cache_janitor_stop()`
- `pili_file_writer_open(const char *path, int append) -> void *`
- `pili_file_writer_write(void *writer, const unsigned char *data, size_t len) -> int`
- `pili_file_writer_close(void *writer) -> int`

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

The play URL operation accepts an endpoint, unsigned query parameters, a WBI
mixin key and request headers. Rust creates the play URL signing fields and
DM parameters, retries transient connection failures, and returns the decoded
API JSON plus response cookies. Dart supplies the account-specific cookie
header and continues to map the API result into the existing playback model.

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
exports the request, string-free and streaming-proxy symbols. The adapter is not a replacement for the general `Request`/Dio API layer yet.

## Build and test the core

From `rust/http_engine`:

```sh
cargo test
cargo build --release
```

The crate produces a `cdylib` as well as an `rlib`. Native packaging is wired
up for these targets:

- Android: the `Build` workflow uses `cargo ndk` for arm64-v8a, armeabi-v7a and
  x86_64 and packages the `.so` files from `android/app/src/main/jniLibs`.
- Windows: `win_x64.yml` runs `cargo build --release`; `windows/CMakeLists.txt`
  copies `piliplus_http_engine.dll` next to the executable.
- Linux: `linux_x64.yml` runs `cargo build --release`; `linux/CMakeLists.txt`
  copies `libpiliplus_http_engine.so` into the bundle's `lib/` directory.

iOS and macOS still need static-library or framework packaging before the Rust
paths can be enabled there; the adapter falls back to direct mpv playback when
the dynamic library cannot be loaded.


## Video streaming proxy

The play URL API request and remote media streaming bridge now use Rust when
the native library is available. The player continues to use `media_kit`/mpv
for decoding, hardware acceleration, audio/video synchronization, subtitles
and playback controls.
For remote `NetworkSource` media, the Dart player opens the direct CDN URLs
first. If mpv reports that the media cannot be opened, it retries the same
video and DASH audio URLs through the loopback Rust streaming proxy when that
proxy is available and the source is not an HLS/live playlist. HLS playlists
stay on the direct path because their child segment URLs are relative to the
playlist and cannot be rewritten by the proxy.

The Rust play URL request also falls back to the Dio request path when the
native call fails, so a native transport or signing error does not prevent
playback.

The Rust proxy:

- Binds only to `127.0.0.1` on an ephemeral port and uses a per-process token.
- Streams upstream response chunks instead of buffering complete media files.
- Forwards HTTP `Range`, `If-Range` and configured User-Agent/Referer headers.
  Conditional validators are intentionally not forwarded because proxy media
  responses use a no-store policy.
- Preserves status codes and media headers such as `Content-Range`,
  `Accept-Ranges`, `Content-Length`, `ETag` and `Last-Modified`.
- Restricts upstream URLs to HTTP(S) and blocks obvious localhost/private IP
  literals.

The C ABI adds `pili_http_proxy_start()` and `pili_http_proxy_stop()`.
The Dart player only uses the proxy as a fallback and only when the native
library exports these symbols. This is an opt-in-by-availability migration
path, not proof that native libraries are already packaged in app builds.

## Resource manager

`CacheManager` asks Rust to measure and clear the platform temporary/cache
directory, and `DownloadManager` writes downloaded chunks through a Rust-owned
file handle when the native library exports the resource symbols. Both paths
fall back to the existing Dart file/cache implementation when the library or a
symbol is unavailable.

## Signed Android build

Run the `Build` workflow manually with `build_android` enabled and
`signed_release` enabled to build ABI-split release APKs. Configure these
repository Actions secrets first:

- `ANDROID_KEYSTORE_BASE64`: the keystore file encoded as one base64 line.
- `ANDROID_KEY_ALIAS`: the signing key alias.
- `ANDROID_STORE_PASSWORD`: the keystore password.
- `ANDROID_KEY_PASSWORD`: the key password.

The workflow writes the keystore and `android/key.properties` only on the
runner, builds release APKs with the Rust libraries, verifies their signatures,
and uploads all three ABI APKs. Push builds on `main` use the debug APK
validation path instead: they build `app-debug.apk`, verify that the Rust
library is packaged for every ABI, and upload the
`piliplus-android-debug-apk` artifact.

Known next steps before calling video migration complete: build/package the
Rust cdylib for each Flutter target, exercise the direct-to-proxy playback
fallback on real Bilibili DASH URLs, verify redirects and DNS/private-address
handling, and test PiP/background playback and all supported platforms. Direct
mpv playback remains the primary path; the Rust proxy is only a fallback for
open failures.

## Native lifecycle and cache policy

The Rust cache janitor is started after Flutter has resolved the app-private
temporary directory. It scans a dedicated `piliplus_tmp` subdirectory every 24
hours and removes only files older than seven days. It never scans the image
cache directory. Desktop is intentionally excluded because its temporary root
may be shared with unrelated applications. The janitor runs on the process-wide Tokio runtime
and is stopped during orderly application shutdown.

The streaming proxy sends no-cache/no-store request directives upstream and
returns no-store responses to mpv. Conditional validators are not forwarded,
while Range and If-Range are retained for seeking and segmented playback.
This prevents client-side reuse of stale proxy responses; a CDN may still apply
its own edge policy and cannot be forcibly purged by request headers.

The player asks for a fresh play URL after recognized expired-CDN responses
(HTTP 403/404/410). The page's hot-reload callback owns the API request and
replaces the media source; Rust only classifies the error and chooses the
refresh policy. Direct media requests also receive no-cache headers.

## Manager ownership

- Rust owns pure playback policy, shared player reference-count decisions,
  streaming proxy state, file writer handles, cache measurement/cleanup,
  periodic stale-temp pruning, and the shared HTTP runtime/client.
- Dart retains Flutter widget state, platform audio focus/audio_service,
  permission and window APIs, GetX page orchestration, and image-cache package
  integration. These are platform/plugin adapters rather than portable Rust
  managers.
- Download queue orchestration and account/cookie interception are still Dart
  implementations. The current Rust file writer is only the storage primitive;
  it does not yet replace Dio streaming, cancellation, CookieJar persistence,
  or download queue state.
- Do not delete Dart fallback paths until the Rust library is packaged and
  integration-tested on every target. In particular, Apple static-library
  packaging is still required before the native path can be considered
  universally available.

## Migration boundary

Do not remove Dio yet. The current Dart request layer also owns account
interceptors, Cookie state, retry policy, response decompression, proxy
settings, cancellation and download handling. Those behaviors need explicit
Rust equivalents and integration tests before individual request categories
are migrated. Media playback requests issued internally by mpv are separate
from the Dart API request layer.
