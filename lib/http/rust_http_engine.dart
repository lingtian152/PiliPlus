import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _RequestNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _RequestDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _RequestBinaryNative = Pointer<Uint8> Function(
  Pointer<Utf8>,
  Pointer<IntPtr>,
);
typedef _RequestBinaryDart = Pointer<Uint8> Function(
  Pointer<Utf8>,
  Pointer<IntPtr>,
);
typedef _InitializeNative = Int32 Function();
typedef _InitializeDart = int Function();
typedef _VideoUrlNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _VideoUrlDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);
typedef _BytesFreeNative = Void Function(Pointer<Uint8>, IntPtr);
typedef _BytesFreeDart = void Function(Pointer<Uint8>, int);
typedef _ProxyStartNative = Pointer<Utf8> Function();
typedef _ProxyStartDart = Pointer<Utf8> Function();
typedef _ProxyStopNative = Void Function();
typedef _ProxyStopDart = void Function();
typedef _DanmakuSelectNative = Int32 Function(Pointer<Utf8>);
typedef _DanmakuSelectDart = int Function(Pointer<Utf8>);
typedef _PlayerMediaNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerMediaDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerStateNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerStateDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerErrorPolicyNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerErrorPolicyDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerProgressNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerProgressDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerHeartbeatNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerHeartbeatDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerQueueNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerQueueDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerLifecycleNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _PlayerLifecycleDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _CacheOperationNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _CacheOperationDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _CacheJanitorStartNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _CacheJanitorStartDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _CacheJanitorStopNative = Void Function();
typedef _CacheJanitorStopDart = void Function();
typedef _FileWriterOpenNative = Pointer<Void> Function(Pointer<Utf8>, Int32);
typedef _FileWriterOpenDart = Pointer<Void> Function(Pointer<Utf8>, int);
typedef _FileWriterWriteNative = Int32 Function(
  Pointer<Void>,
  Pointer<Uint8>,
  IntPtr,
);
typedef _FileWriterWriteDart = int Function(
  Pointer<Void>,
  Pointer<Uint8>,
  int,
);
typedef _FileWriterCloseNative = Int32 Function(Pointer<Void>);
typedef _FileWriterCloseDart = int Function(Pointer<Void>);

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
  static _InitializeDart? _initialize;
  static _RequestDart? _request;
  static _RequestBinaryDart? _requestBinary;
  static _BytesFreeDart? _bytesFree;
  static bool _binaryLookupAttempted = false;
  static _VideoUrlDart? _videoUrl;
  static _FreeDart? _free;
  static _ProxyStartDart? _proxyStart;
  static _ProxyStopDart? _proxyStop;
  static _DanmakuSelectDart? _danmakuSelect;
  static _PlayerMediaDart? _playerMediaProcess;
  static _PlayerMediaDart? _playerMediaPlan;
  static _PlayerMediaDart? _playerBufferOptions;
  static _PlayerStateDart? _playerStateProcess;
  static _PlayerErrorPolicyDart? _playerErrorPolicy;
  static _PlayerProgressDart? _playerProgressProcess;
  static _PlayerHeartbeatDart? _playerHeartbeatPolicy;
  static _PlayerHeartbeatDart? _playerHeartbeatReset;
  static _PlayerQueueDart? _playerQueueCompletion;
  static _PlayerLifecycleDart? _playerLifecycleProcess;
  static _CacheOperationDart? _cacheMeasure;
  static _CacheOperationDart? _cacheClear;
  static _CacheJanitorStartDart? _cacheJanitorStart;
  static _CacheJanitorStopDart? _cacheJanitorStop;
  static _FileWriterOpenDart? _fileWriterOpen;
  static _FileWriterWriteDart? _fileWriterWrite;
  static _FileWriterCloseDart? _fileWriterClose;
  static ({int port, String token})? _proxyEndpoint;

  /// Initializes the Rust runtime and HTTP client before the first request.
  ///
  /// Returns false when the optional native library is not packaged for the
  /// current platform or its initialization fails; callers should keep the
  /// Dart/Dio fallback available.
  static bool initialize() {
    try {
      final library = _library ??= _openLibrary();
      final initialize = _initialize ??= library
          .lookupFunction<_InitializeNative, _InitializeDart>(
            'pili_http_engine_init',
          );
      return initialize() == 0;
    } on Object {
      return false;
    }
  }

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
      final binaryRequest = _requestBinary;
      final bytesFree = _bytesFree;
      if (binaryRequest != null && bytesFree != null) {
        final outputLength = calloc<IntPtr>();
        try {
          final output = binaryRequest(input, outputLength);
          final length = outputLength.value;
          if (output == nullptr) {
            throw StateError('Rust HTTP engine returned a null response');
          }
          try {
            if (length < 4)
              throw const FormatException('Invalid binary HTTP response');
            final bytes = output.asTypedList(length);
            final metadataLength = ByteData.sublistView(
              bytes,
              0,
              4,
            ).getUint32(0, Endian.little);
            if (metadataLength > length - 4) {
              throw const FormatException(
                'Invalid HTTP response metadata length',
              );
            }
            final metadata = jsonDecode(
              utf8.decode(bytes.sublist(4, 4 + metadataLength)),
            );
            if (metadata is! Map<String, dynamic>) {
              throw const FormatException(
                'Invalid Rust HTTP response metadata',
              );
            }
            final error = metadata['error'];
            if (error != null) throw StateError(error.toString());
            final headers =
                (metadata['headers'] as Map?)?.map(
                  (key, value) => MapEntry(key.toString(), value.toString()),
                ) ??
                const <String, String>{};
            final ownedBytes = Uint8List.fromList(bytes);
            final bodyOffset = 4 + metadataLength;
            return RustHttpResponse(
              statusCode: metadata['status'] as int,
              url: metadata['url'] as String,
              headers: Map<String, String>.unmodifiable(headers),
              bodyBytes: Uint8List.sublistView(ownedBytes, bodyOffset),
            );
          } finally {
            bytesFree(output, length);
          }
        } finally {
          calloc.free(outputLength);
        }
      }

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

  /// Computes the size of files below [directory], excluding [exclude] when
  /// it is a direct child. Returns null if the Rust library is unavailable.
  static Future<int?> measureCacheDirectory(
    String directory, {
    String? exclude,
  }) => Isolate.run(
    () => _cacheCall({
      'path': directory,
      'exclude': ?exclude,
    }, clear: false),
  );

  /// Deletes direct children of [directory], preserving [exclude].
  static Future<bool> clearCacheDirectory(
    String directory, {
    String? exclude,
  }) async =>
      await Isolate.run(
        () => _cacheCall({
          'path': directory,
          'exclude': ?exclude,
        }, clear: true),
      ) !=
      null;

  /// Start the native periodic cleanup task for old temporary files.
  /// The Rust task skips [exclude] and keeps files newer than [maxAge].
  static bool startCacheJanitor(
    String directory, {
    String? exclude,
    Duration maxAge = const Duration(days: 7),
    Duration interval = const Duration(hours: 24),
  }) {
    try {
      final library = _library ??= _openLibrary();
      final start = _cacheJanitorStart ??= library
          .lookupFunction<_CacheJanitorStartNative, _CacheJanitorStartDart>(
            'pili_cache_janitor_start',
          );
      final free = _free ??= library.lookupFunction<_FreeNative, _FreeDart>(
        'pili_http_string_free',
      );
      final input = jsonEncode({
        'path': directory,
        'exclude': ?exclude,
        'max_age_secs': maxAge.inSeconds,
        'interval_secs': interval.inSeconds,
      }).toNativeUtf8(allocator: calloc);
      try {
        final output = start(input);
        if (output == nullptr) return false;
        try {
          final decoded = jsonDecode(output.toDartString());
          return decoded is Map<String, dynamic> && decoded['ok'] == true;
        } finally {
          free(output);
        }
      } finally {
        calloc.free(input);
      }
    } on Object {
      return false;
    }
  }

  /// Stop native background tasks before an orderly application shutdown.
  /// The process-wide Tokio runtime itself intentionally lives until process exit.
  static void shutdown() {
    try {
      final library = _library ??= _openLibrary();
      final stopJanitor = _cacheJanitorStop ??= library
          .lookupFunction<_CacheJanitorStopNative, _CacheJanitorStopDart>(
            'pili_cache_janitor_stop',
          );
      stopJanitor();
    } on Object {
      // Native library may be absent or already unloading.
    }
    try {
      final library = _library ??= _openLibrary();
      final stopProxy = _proxyStop ??= library
          .lookupFunction<_ProxyStopNative, _ProxyStopDart>(
            'pili_http_proxy_stop',
          );
      stopProxy();
      _proxyEndpoint = null;
    } on Object {
      // Native library may be absent or already unloading.
    }
  }

  static int? _cacheCall(Map<String, Object?> spec, {required bool clear}) {
    try {
      final library = _library ??= _openLibrary();
      final operation = clear
          ? (_cacheClear ??= library
                .lookupFunction<_CacheOperationNative, _CacheOperationDart>(
                  'pili_cache_clear',
                ))
          : (_cacheMeasure ??= library
                .lookupFunction<_CacheOperationNative, _CacheOperationDart>(
                  'pili_cache_measure',
                ));
      final free = _free ??= library.lookupFunction<_FreeNative, _FreeDart>(
        'pili_http_string_free',
      );
      final input = jsonEncode(spec).toNativeUtf8(allocator: calloc);
      try {
        final output = operation(input);
        if (output == nullptr) return null;
        try {
          final decoded = jsonDecode(output.toDartString());
          if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
            return null;
          }
          return clear ? 0 : (decoded['bytes'] as num).toInt();
        } finally {
          free(output);
        }
      } finally {
        calloc.free(input);
      }
    } on Object {
      return null;
    }
  }

  /// Opens a Rust-owned file writer, returning null when the native library is
  /// unavailable. The caller must close the writer exactly once.
  static RustFileWriter? openFileWriter(String path, {required bool append}) {
    try {
      final library = _library ??= _openLibrary();
      final open = _fileWriterOpen ??= library
          .lookupFunction<_FileWriterOpenNative, _FileWriterOpenDart>(
            'pili_file_writer_open',
          );
      final write = _fileWriterWrite ??= library
          .lookupFunction<_FileWriterWriteNative, _FileWriterWriteDart>(
            'pili_file_writer_write',
          );
      final close = _fileWriterClose ??= library
          .lookupFunction<_FileWriterCloseNative, _FileWriterCloseDart>(
            'pili_file_writer_close',
          );
      final nativePath = path.toNativeUtf8(allocator: calloc);
      try {
        final handle = open(nativePath, append ? 1 : 0);
        if (handle == nullptr) return null;
        return RustFileWriter._(handle, write, close);
      } finally {
        calloc.free(nativePath);
      }
    } on Object {
      return null;
    }
  }

  /// Applies a playback lifecycle event using the Rust state machine.
  ///
  /// Returns the next status, or null when the native engine is unavailable.
  static String? processPlayerState({
    required String event,
  }) {
    try {
      final library = _library ??= _openLibrary();
      final process = _playerStateProcess ??= library
          .lookupFunction<_PlayerStateNative, _PlayerStateDart>(
            'pili_player_state_process',
          );
      final free = _free ??= library.lookupFunction<_FreeNative, _FreeDart>(
        'pili_http_string_free',
      );
      final input = jsonEncode({
        'event': event,
      }).toNativeUtf8(allocator: calloc);
      try {
        final output = process(input);
        if (output == nullptr) return null;
        try {
          final decoded = jsonDecode(output.toDartString());
          if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
            return null;
          }
          return decoded['status'] as String?;
        } finally {
          free(output);
        }
      } finally {
        calloc.free(input);
      }
    } on Object {
      return null;
    }
  }

  /// Classifies playback errors using the Rust player policy engine.
  /// Returns null when the native engine is unavailable.
  static Map<String, Object?>? processPlayerErrorPolicy({
    required String event,
    required bool isLive,
    required bool isNetwork,
    required bool isHls,
    required bool proxyFallback,
    required bool proxyFallbackPending,
  }) {
    try {
      final library = _library ??= _openLibrary();
      final process = _playerErrorPolicy ??= library
          .lookupFunction<_PlayerErrorPolicyNative, _PlayerErrorPolicyDart>(
            'pili_player_error_policy',
          );
      final free = _free ??= library.lookupFunction<_FreeNative, _FreeDart>(
        'pili_http_string_free',
      );
      final input = jsonEncode({
        'event': event,
        'is_live': isLive,
        'is_network': isNetwork,
        'is_hls': isHls,
        'proxy_fallback': proxyFallback,
        'proxy_fallback_pending': proxyFallbackPending,
        'rust_available': true,
      }).toNativeUtf8(allocator: calloc);
      try {
        final output = process(input);
        if (output == nullptr) return null;
        try {
          final decoded = jsonDecode(output.toDartString());
          if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
            return null;
          }
          return decoded;
        } finally {
          free(output);
        }
      } finally {
        calloc.free(input);
      }
    } on Object {
      return null;
    }
  }

  /// Applies Rust progress-event policy; null means use the Dart fallback.
  static Map<String, Object?>? processPlayerProgress({
    required int previousSeconds,
    required int positionMilliseconds,
    required bool isPlaying,
  }) {
    try {
      final library = _library ??= _openLibrary();
      final process = _playerProgressProcess ??= library
          .lookupFunction<_PlayerProgressNative, _PlayerProgressDart>(
            'pili_player_progress_process',
          );
      final free = _free ??= library.lookupFunction<_FreeNative, _FreeDart>(
        'pili_http_string_free',
      );
      final input = jsonEncode({
        'previous_seconds': previousSeconds,
        'position_milliseconds': positionMilliseconds,
        'is_playing': isPlaying,
      }).toNativeUtf8(allocator: calloc);
      try {
        final output = process(input);
        if (output == nullptr) return null;
        try {
          final decoded = jsonDecode(output.toDartString());
          if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
            return null;
          }
          return decoded;
        } finally {
          free(output);
        }
      } finally {
        calloc.free(input);
      }
    } on Object {
      return null;
    }
  }

  /// Applies Rust heartbeat eligibility and throttling policy.
  static Map<String, Object?>? processPlayerHeartbeat({
    required int progress,
    required String event,
    required bool isLive,
    required bool enabled,
    required bool isPaused,
    required bool isManual,
    required bool isCompleted,
    required bool nearEnd,
  }) {
    try {
      final library = _library ??= _openLibrary();
      final process = _playerHeartbeatPolicy ??= library
          .lookupFunction<_PlayerHeartbeatNative, _PlayerHeartbeatDart>(
            'pili_player_heartbeat_policy',
          );
      final free = _free ??= library.lookupFunction<_FreeNative, _FreeDart>(
        'pili_http_string_free',
      );
      final input = jsonEncode({
        'progress': progress,
        'event': event,
        'is_live': isLive,
        'enabled': enabled,
        'is_paused': isPaused,
        'is_manual': isManual,
        'is_completed': isCompleted,
        'near_end': nearEnd,
      }).toNativeUtf8(allocator: calloc);
      try {
        final output = process(input);
        if (output == nullptr) return null;
        try {
          final decoded = jsonDecode(output.toDartString());
          if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
            return null;
          }
          return decoded;
        } finally {
          free(output);
        }
      } finally {
        calloc.free(input);
      }
    } on Object {
      return null;
    }
  }

  /// Resets Rust's heartbeat checkpoint after a seek or media change.
  static bool resetPlayerHeartbeat(int progress) {
    try {
      final library = _library ??= _openLibrary();
      final process = _playerHeartbeatReset ??= library
          .lookupFunction<_PlayerHeartbeatNative, _PlayerHeartbeatDart>(
            'pili_player_heartbeat_reset',
          );
      final free = _free ??= library.lookupFunction<_FreeNative, _FreeDart>(
        'pili_http_string_free',
      );
      final input = jsonEncode({'progress': progress}).toNativeUtf8(
        allocator: calloc,
      );
      try {
        final output = process(input);
        if (output == nullptr) return false;
        try {
          final decoded = jsonDecode(output.toDartString());
          return decoded is Map<String, dynamic> && decoded['error'] == null;
        } finally {
          free(output);
        }
      } finally {
        calloc.free(input);
      }
    } on Object {
      return false;
    }
  }

  /// Applies Rust player instance acquire/release lifecycle policy.
  static Map<String, Object?>? processPlayerLifecycle({
    required String event,
    bool forceClose = false,
  }) {
    try {
      final library = _library ??= _openLibrary();
      final process = _playerLifecycleProcess ??= library
          .lookupFunction<_PlayerLifecycleNative, _PlayerLifecycleDart>(
            'pili_player_lifecycle_process',
          );
      final free = _free ??= library.lookupFunction<_FreeNative, _FreeDart>(
        'pili_http_string_free',
      );
      final input = jsonEncode({
        'event': event,
        'force_close': forceClose,
      }).toNativeUtf8(allocator: calloc);
      try {
        final output = process(input);
        if (output == nullptr) return null;
        try {
          final decoded = jsonDecode(output.toDartString());
          if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
            return null;
          }
          return decoded;
        } finally {
          free(output);
        }
      } finally {
        calloc.free(input);
      }
    } on Object {
      return null;
    }
  }

  /// Resolves the deterministic end-of-item action from the repeat setting.
  static String? processPlayerQueueCompletion(int repeatMode) {
    try {
      final library = _library ??= _openLibrary();
      final process = _playerQueueCompletion ??= library
          .lookupFunction<_PlayerQueueNative, _PlayerQueueDart>(
            'pili_player_queue_completion',
          );
      final free = _free ??= library.lookupFunction<_FreeNative, _FreeDart>(
        'pili_http_string_free',
      );
      final input = jsonEncode({'repeat_mode': repeatMode}).toNativeUtf8(
        allocator: calloc,
      );
      try {
        final output = process(input);
        if (output == nullptr) return null;
        try {
          final decoded = jsonDecode(output.toDartString());
          if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
            return null;
          }
          return decoded['action'] as String?;
        } finally {
          free(output);
        }
      } finally {
        calloc.free(input);
      }
    } on Object {
      return null;
    }
  }

  /// Builds a playback URI and HLS routing hint in the Rust player core.
  ///
  /// Returns null when the native engine is unavailable or rejects the input.
  static Map<String, Object?>? processPlayerMedia({
    required String video,
    String? audio,
    required bool onlyPlayAudio,
  }) {
    try {
      final library = _library ??= _openLibrary();
      final process = _playerMediaProcess ??= library
          .lookupFunction<_PlayerMediaNative, _PlayerMediaDart>(
            'pili_player_media_process',
          );
      final free = _free ??= library.lookupFunction<_FreeNative, _FreeDart>(
        'pili_http_string_free',
      );
      final input = jsonEncode({
        'video': video,
        'audio': audio,
        'only_play_audio': onlyPlayAudio,
      }).toNativeUtf8(allocator: calloc);
      try {
        final output = process(input);
        if (output == nullptr) return null;
        try {
          final decoded = jsonDecode(output.toDartString());
          if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
            return null;
          }
          return decoded;
        } finally {
          free(output);
        }
      } finally {
        calloc.free(input);
      }
    } on Object {
      return null;
    }
  }

  /// Plans the media URI and proxy routing through the Rust playback engine.
  ///
  /// Returns null when the native library does not export the planner; callers
  /// can then use the existing Dart compatibility path.
  static Map<String, Object?>? planPlayerMedia({
    required String video,
    String? audio,
    required bool onlyPlayAudio,
    required bool useProxy,
    required bool isLive,
    Map<String, String> headers = const {},
  }) {
    try {
      final library = _library ??= _openLibrary();
      final process = _playerMediaPlan ??= library
          .lookupFunction<_PlayerMediaNative, _PlayerMediaDart>(
            'pili_player_media_plan',
          );
      final free = _free ??= library.lookupFunction<_FreeNative, _FreeDart>(
        'pili_http_string_free',
      );
      final input = jsonEncode({
        'video': video,
        'audio': audio,
        'only_play_audio': onlyPlayAudio,
        'use_proxy': useProxy,
        'is_live': isLive,
        'headers': headers,
      }).toNativeUtf8(allocator: calloc);
      try {
        final output = process(input);
        if (output == nullptr) return null;
        try {
          final decoded = jsonDecode(output.toDartString());
          if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
            return null;
          }
          return decoded;
        } finally {
          free(output);
        }
      } finally {
        calloc.free(input);
      }
    } on Object {
      return null;
    }
  }

  /// Calculates mpv cache options using the Rust playback engine.
  static Map<String, String>? processPlayerBufferOptions({
    required double bufferSizeMb,
    required double bufferSeconds,
    double playbackSpeed = 1,
    bool isLive = false,
    bool audioOnly = false,
    double liveBufferSizeMb = 0,
    double liveBufferSeconds = 0,
  }) {
    try {
      final library = _library ??= _openLibrary();
      final process = _playerBufferOptions ??= library
          .lookupFunction<_PlayerMediaNative, _PlayerMediaDart>(
            'pili_player_buffer_options',
          );
      final free = _free ??= library.lookupFunction<_FreeNative, _FreeDart>(
        'pili_http_string_free',
      );
      final input = jsonEncode({
        'buffer_size_mb': bufferSizeMb,
        'buffer_secs': bufferSeconds,
        'playback_speed': playbackSpeed,
        'is_live': isLive,
        'audio_only': audioOnly,
        'live_buffer_size_mb': liveBufferSizeMb,
        'live_buffer_secs': liveBufferSeconds,
      }).toNativeUtf8(allocator: calloc);
      try {
        final output = process(input);
        if (output == nullptr) return null;
        try {
          final decoded = jsonDecode(output.toDartString());
          if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
            return null;
          }
          return decoded.map((key, value) => MapEntry(key, value.toString()));
        } finally {
          free(output);
        }
      } finally {
        calloc.free(input);
      }
    } on Object {
      return null;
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
    if (!_binaryLookupAttempted) {
      _binaryLookupAttempted = true;
      try {
        _requestBinary = library
            .lookupFunction<_RequestBinaryNative, _RequestBinaryDart>(
              'pili_http_request_binary',
            );
        _bytesFree = library.lookupFunction<_BytesFreeNative, _BytesFreeDart>(
          'pili_http_bytes_free',
        );
      } on Object {
        _requestBinary = null;
        _bytesFree = null;
      }
    }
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

/// Owns a file handle opened by Rust and releases it on [close].
class RustFileWriter {
  RustFileWriter._(this._handle, this._write, this._close);

  Pointer<Void> _handle;
  final _FileWriterWriteDart _write;
  final _FileWriterCloseDart _close;

  bool write(Uint8List bytes) {
    if (_handle == nullptr) return false;
    if (bytes.isEmpty) return true;
    final nativeBytes = calloc<Uint8>(bytes.length);
    try {
      nativeBytes.asTypedList(bytes.length).setAll(0, bytes);
      return _write(_handle, nativeBytes, bytes.length) == 0;
    } finally {
      calloc.free(nativeBytes);
    }
  }

  bool close() {
    final handle = _handle;
    if (handle == nullptr) return true;
    _handle = nullptr;
    return _close(handle) == 0;
  }
}
