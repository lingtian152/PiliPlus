# Go native core (migration in progress)

This module is the Go replacement for `rust/http_engine`. It builds a C-shared library whose exported ABI is consumed by Flutter's existing FFI adapter.

## Build

Requires Go 1.23+ and CGO. From this directory:

```sh
CGO_ENABLED=1 go test ./...
CGO_ENABLED=1 go build -buildmode=c-shared -o libpiliplus_http_engine.so .
```

Use `piliplus_http_engine.dll` on Windows and `libpiliplus_http_engine.dylib` on macOS. Android builds require the Android NDK clang toolchain and one build per target ABI.

## First migration slice

Implemented in this slice: pooled HTTP requests, bounded response reads, retry policy, WBI play-URL signing, local streaming proxy with Range forwarding, danmaku track selection, cache measurement/clearing, buffered file writer, and the existing C ABI memory ownership rules.

The Dart adapter and Rust packaging are intentionally not switched yet. Player state/media/audio policy exports and platform packaging are next; keep the current Rust/Dio fallback active until the Go ABI passes cross-platform and playback integration tests. The proxy currently rejects private IP literals; DNS-resolved private-address blocking is still required before enabling it with untrusted URLs.
