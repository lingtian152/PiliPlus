import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _RequestNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _RequestDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);

/// Raw response returned by the Rust HTTP engine.
class RustHttpResponse {
  const RustHttpResponse({
    required this.statusCode,
    required this.url,
    required this.headers,
    required this.bodyBytes,
  });

  final int statusCode;
  final String url;
  final Map<String, String> headers;
  final Uint8List bodyBytes;

  String bodyText({bool allowMalformed = true}) =>
      utf8.decode(bodyBytes, allowMalformed: allowMalformed);

  Object? bodyJson() => jsonDecode(bodyText());
}

/// Low-level FFI adapter for the Rust HTTP engine.
///
/// This adapter is deliberately not wired into [Request] / Dio yet. The native
/// library must be packaged for the current target before requests can run.
abstract final class RustHttpEngine {
  static DynamicLibrary? _library;
  static _RequestDart? _request;
  static _FreeDart? _free;

  /// Whether the Rust cdylib is present and exports the expected C ABI.
  static bool get isAvailable {
    try {
      _bindings();
      return true;
    } on Object {
      return false;
    }
  }

  /// Sends a JSON-compatible request on a worker isolate so the synchronous
  /// C ABI call does not block Flutter's UI isolate.
  static Future<RustHttpResponse> request({
    required String method,
    required String url,
    Map<String, String> headers = const {},
    Map<String, dynamic>? query,
    Object? body,
    Duration timeout = const Duration(seconds: 30),
  }) {
    return Isolate.run(
      () => _requestOnWorker({
        'method': method,
        'url': url,
        'headers': headers,
        'query': query,
        'body': body,
        'timeout_ms': timeout.inMilliseconds,
      }),
    );
  }

  static RustHttpResponse _requestOnWorker(Map<String, Object?> spec) {
    final (request, free) = _bindings();
    final input = jsonEncode(spec).toNativeUtf8(allocator: calloc);
    try {
      final output = request(input);
      if (output == nullptr) {
        throw StateError('Rust HTTP engine returned a null response');
      }
      try {
        final decoded = jsonDecode(output.toDartString());
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('Invalid Rust HTTP response');
        }
        final error = decoded['error'];
        if (error != null) {
          throw StateError(error.toString());
        }
        final headers = (decoded['headers'] as Map?)?.map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            ) ??
            const <String, String>{};
        return RustHttpResponse(
          statusCode: decoded['status'] as int,
          url: decoded['url'] as String,
          headers: Map<String, String>.unmodifiable(headers),
          bodyBytes: base64Decode(decoded['body_base64'] as String),
        );
      } finally {
        free(output);
      }
    } finally {
      calloc.free(input);
    }
  }

  static (_RequestDart, _FreeDart) _bindings() {
    if (_request != null && _free != null) {
      return (_request!, _free!);
    }

    final library = _library ??= _openLibrary();
    _request = library.lookupFunction<_RequestNative, _RequestDart>(
      'pili_http_request',
    );
    _free = library.lookupFunction<_FreeNative, _FreeDart>(
      'pili_http_string_free',
    );
    return (_request!, _free!);
  }

  static DynamicLibrary _openLibrary() {
    if (Platform.isIOS || Platform.isMacOS) {
      // Apple targets can statically link the Rust library into the app binary.
      return DynamicLibrary.process();
    }
    if (Platform.isAndroid || Platform.isLinux) {
      return DynamicLibrary.open('libpiliplus_http_engine.so');
    }
    if (Platform.isWindows) {
      return DynamicLibrary.open('piliplus_http_engine.dll');
    }
    throw UnsupportedError('Rust HTTP engine is unsupported on this platform');
  }
}
