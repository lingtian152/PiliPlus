# Go native engine migration

This module is a staged Go replacement for the Rust native engine. It now
implements the full exported C symbol surface, but the application has not yet
been switched to load the Go library. Keep the existing Rust library and
Dart/Dio fallback until ABI parity, native builds and runtime behavior are
verified on every supported platform.

## Implemented in Go

- HTTP transport: methods, headers, query parameters, JSON bodies, redirect
  limits, timeouts, bounded retries, 16 MiB response limit, JSON/base64 and
  binary response formats.
- WBI play URL signing: canonical query encoding, MD5 signature, random dm
  parameters, timestamp, 8 MiB response limit, JSON parsing and raw cookies.
- Loopback streaming proxy: random token, localhost-only listener, upstream
  URL validation, private/loopback address rejection, redirect checks, range
  forwarding, selected response headers and retries.
- Playback media URI composition, HLS detection, proxy-aware audio/video EDL.
- mpv cache/buffer option calculation.
- Ten-band EQ and limiter filter generation.
- Danmaku scroll-track selection.
- Player state, error, progress, heartbeat, queue completion and lifecycle
  policies, including the shared player/heartbeat state.
- Cache measurement/clear with excluded-child support.
- Buffered file writer with append/truncate support.
- C ABI exports matching the Rust symbols, plus C-allocated opaque file-writer
  handles. A Linux test and shared-library build workflow is included.

## Remaining migration work

- Verify every JSON edge case and behavioral contract against Rust tests.
- Integrate the Go library into Dart FFI without changing the public Dart API.
- Configure and test Windows, Linux, macOS, Android and iOS packaging. Go
  c-shared support is not a universal solution for all Apple/mobile targets;
  the iOS path may require a static archive/framework or continued Dart fallback.
- Run end-to-end playback, HTTP, proxy, cache and file-writer tests on devices.
- Only after those checks should Rust sources, Cargo configuration and Rust
  CI/build steps be removed.

## Build and test

From this directory:

    go test ./...
    go build -buildmode=c-shared -o libpiliplus_http_engine.so .

The c-shared build requires CGO and a target C toolchain. The CI workflow tests
the Go module and builds the Linux shared library.
