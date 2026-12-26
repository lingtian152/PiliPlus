/// Public Go-native engine entry point.
///
/// The implementation currently keeps the original FFI adapter's method and
/// response contracts so existing playback behavior can migrate without
/// changing callers' data handling. The native library loaded on Android,
/// Linux and Windows is built from go/http_engine.
///
/// The Rust-named adapter remains exported as a compatibility surface for
/// callers that have not migrated yet.
import 'rust_http_engine.dart' as legacy;

export 'rust_http_engine.dart'
    show GoHttpResponse, GoVideoUrlResponse, GoFileWriter;

/// Go-backed native HTTP and playback engine.
typedef GoHttpEngine = legacy.GoHttpEngine;

/// Go-backed file writer handle.
typedef GoFileWriter = legacy.GoFileWriter;
typedef GoVideoUrlResponse = legacy.GoVideoUrlResponse;
typedef GoHttpResponse = legacy.GoHttpResponse;
