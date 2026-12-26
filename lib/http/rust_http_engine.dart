/// Compatibility exports for code still using the former Rust adapter path.
///
/// Android, Linux and Windows package the Go implementation under the
/// established C ABI/library names. Apple targets remain on the existing
/// statically linked implementation until the Go c-archive integration lands.
import 'go_http_engine.dart';

export 'go_http_engine.dart';

@Deprecated('Import go_http_engine.dart and use GoHttpEngine')
typedef RustHttpEngine = GoHttpEngine;
@Deprecated('Use GoHttpResponse')
typedef RustHttpResponse = GoHttpResponse;
@Deprecated('Use GoVideoUrlResponse')
typedef RustVideoUrlResponse = GoVideoUrlResponse;
@Deprecated('Use GoFileWriter')
typedef RustFileWriter = GoFileWriter;
