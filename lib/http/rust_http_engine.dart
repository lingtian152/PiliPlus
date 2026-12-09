import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _RequestNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _RequestDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _VideoUrlNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _VideoUrlDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);
typedef _ProxyStartNative = Pointer<Utf8> Function();
typedef _ProxyStartDart = Pointer<Utf8> Function();
typedef _ProxyStopNative = Void Function();
typedef _ProxyStopDart = void Function();
typedef _DanmakuSelectNative = Int32 Function(Pointer<Utf8>);
typedef _DanmakuSelectDart = int Function(Pointer<Utf8>);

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

/// Play URL API response returned by the Rust request/signing path.
class RustVideoUrlResponse {
  const RustVideoUrlResponse({
    required this.statusCode,
    required this.url,
    required this.setCookies,
    required this.data,
  });

  final int statusCode;
  final String url;
  final List<String> setCookies;
  final Map<String, dynamic> data;
}

/// Low-level FFI adapter for the Rust HTTP engine.
///
/// This adapter handles play URL requests and remote player streams when the
/// native library is packaged for the current target. Other API requests use
/// Dio.
abstract final class RustHttpEngine {
  static DynamicLibrary? _library;
  static _RequestDart? _request;
  static _VideoUrlDart? _videoUrl;
  static _FreeDart? _free;
  static _ProxyStartDart? _proxyStart;
  static _ProxyStopDart? _proxyStop;
  static _DanmakuSelectDart? _danmakuSelect;
  static ({int port, String token})? _proxyEndpoint;

  /// Whether the Rust cdylib is present and exports the expected C ABI.
  static bool get isAvailable {
    try {
      _bindings();
      return true;
    } on Object {
      return false;
    }
  }

  /// Rewrites a remote media URL to the local Rust streaming proxy.
  ///
  /// Returns null when the native engine is unavailable; callers must retain
  /// the original URL as a safe fallback.
  static String? proxyUrl(
    String url, {
    Map<String, String> headers = const {},
  }) {
    try {
      _bindings();
      var endpoint = _proxyEndpoint;
      if (endpoint == null) {
        final output = _proxyStart!();
        if (output == nullptr) return null;
        try {
          final decoded = jsonDecode(output.toDartString());
          if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
            return null;
          }
          endpoint = (
            port: decoded['port'] as int,
            token: decoded['token'] as String,
          );
          _proxyEndpoint = endpoint;
        } finally {
          _free!(output);
        }
      }

      final encodedHeaders = base64Encode(utf8.encode(jsonEncode(headers)));
      return Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: endpoint.port,
        path: '/stream/${endpoint.token}',
        queryParameters: {'url': url, 'headers': encodedHeaders},
      ).toString();
    } on Object {
      return null;
    }
  }

  /// Signs and fetches a Bilibili play URL response in Rust.
  static Future<RustVideoUrlResponse> videoUrl({
    required String url,
    required Map<String, Object> params,
    required String mixinKey,
    required Map<String, String> headers,
    Duration timeout = const Duration(seconds: 10),
    int retryCount = 0,
    Duration retryDelay = Duration.zero,
  }) {
    return Isolate.run(
      () => _videoUrlOnWorker({
        'url': url,
        'params': params,
        'mixin_key': mixinKey,
        'headers': headers,
        'timeout_ms': timeout.inMilliseconds,
        'retry_count': retryCount,
        'retry_delay_ms': retryDelay.inMilliseconds,
      }),
    );
  }

  static RustVideoUrlResponse _videoUrlOnWorker(Map<String, Object?> spec) {
    _bindings();
    final input = jsonEncode(spec).toNativeUtf8(allocator: calloc);
    try {
      final output = _videoUrl!(input);
      if (output == nullptr) {
        throw StateError('Rust HTTP engine returned a null play URL response');
      }
      try {
        final decoded = jsonDecode(output.toDartString());
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('Invalid Rust play URL response');
        }
        final error = decoded['error'];
        if (error != null) throw StateError(error.toString());
        final data = decoded['body'];
        if (data is! Map<String, dynamic>) {
          throw const FormatException('Invalid play URL API body');
        }
        return RustVideoUrlResponse(
          statusCode: decoded['status'] as int,
          url: decoded['url'] as String,
          setCookies:
              (decoded['set_cookie'] as List?)
                  ?.map((value) => value.toString())
                  .toList(growable: false) ??
              const <String>[],
          data: data,
        );
      } finally {
        _free!(output);
      }
    } finally {
      calloc.free(input);
    }
  }

  /// Asks the Rust layout engine to choose a scroll track.
  ///
  /// Returns null when the native library is unavailable or rejects the
  /// request; callers must fall back to their Dart layout.
  static int? selectDanmakuTrack({
    required List<({double x, double width})?> tracks,
    required double viewWidth,
    required double newWidth,
    required bool fixedVelocity,
  }) {
    try {
      final library = _library ??= _openLibrary();
      final select = _danmakuSelect ??= library
          .lookupFunction<_DanmakuSelectNative, _DanmakuSelectDart>(
            'pili_danmaku_select_track',
          );
      final input = jsonEncode({
        'tracks': [
          for (final track in tracks)
            if (track == null) null else {'x': track.x, 'width': track.width},
        ],
        'view_width': viewWidth,
        'new_width': newWidth,
        'fixed_velocity': fixedVelocity,
      }).toNativeUtf8(allocator: calloc);
      try {
        return select(input);
      } finally {
        calloc.free(input);
      }
    } on Object {
      return null;
    }
  }

  /// Stops the local proxy. Reserved for application shutdown.
  static void stopStreamingProxy() {
    _proxyStop?.call();
    _proxyEndpoint = null;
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
        final headers =
            (decoded['headers'] as Map?)?.map(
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
    if (_request != null &&
        _videoUrl != null &&
        _free != null &&
        _proxyStart != null &&
        _proxyStop != null) {
      return (_request!, _free!);
    }

    final library = _library ??= _openLibrary();
    _request = library.lookupFunction<_RequestNative, _RequestDart>(
      'pili_http_request',
    );
    _videoUrl = library.lookupFunction<_VideoUrlNative, _VideoUrlDart>(
      'pili_http_video_url',
    );
    _free = library.lookupFunction<_FreeNative, _FreeDart>(
      'pili_http_string_free',
    );
    _proxyStart = library.lookupFunction<_ProxyStartNative, _ProxyStartDart>(
      'pili_http_proxy_start',
    );
    _proxyStop = library.lookupFunction<_ProxyStopNative, _ProxyStopDart>(
      'pili_http_proxy_stop',
    );
    return (_request!, _free!);
  }

  static DynamicLibrary _openLibrary() {
    if (Platform.isIOS || Platform.isMacOS) {
      // Apple targets can statically link the Rust library into the app binary.
      return DynamicLibrary.process();
    }
    if (Platform.isAndroid) {
      return DynamicLibrary.open('libpiliplus_http_engine.so');
    }
    if (Platform.isLinux) {
      final executableDir = File(Platform.resolvedExecutable).parent.path;
      final bundled = File('$executableDir/lib/libpiliplus_http_engine.so');
      if (bundled.existsSync()) {
        return DynamicLibrary.open(bundled.path);
      }
      return DynamicLibrary.open('libpiliplus_http_engine.so');
    }
    if (Platform.isWindows) {
      final executableDir = File(Platform.resolvedExecutable).parent.path;
      final bundled = File('$executableDir/piliplus_http_engine.dll');
      if (bundled.existsSync()) {
        return DynamicLibrary.open(bundled.path);
      }
      return DynamicLibrary.open('piliplus_http_engine.dll');
    }
    throw UnsupportedError('Rust HTTP engine is unsupported on this platform');
  }
}
