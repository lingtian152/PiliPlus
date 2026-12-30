import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'rust/models.dart';

export 'rust/models.dart';

/// Shared signature of every "JSON string in, JSON string out" export.
typedef _JsonNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _JsonDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _BinaryNative = Pointer<Uint8> Function(Pointer<Utf8>, Pointer<IntPtr>);
typedef _BinaryDart = Pointer<Uint8> Function(Pointer<Utf8>, Pointer<IntPtr>);
typedef _BytesFreeNative = Void Function(Pointer<Uint8>, IntPtr);
typedef _BytesFreeDart = void Function(Pointer<Uint8>, int);
typedef _InitializeNative = Int32 Function();
typedef _InitializeDart = int Function();
typedef _StringFreeNative = Void Function(Pointer<Utf8>);
typedef _StringFreeDart = void Function(Pointer<Utf8>);
typedef _ProxyStartNative = Pointer<Utf8> Function();
typedef _ProxyStartDart = Pointer<Utf8> Function();
typedef _StopNative = Void Function();
typedef _StopDart = void Function();
typedef _SelectNative = Int32 Function(Pointer<Utf8>);
typedef _SelectDart = int Function(Pointer<Utf8>);
typedef _OpenNative = Pointer<Void> Function(Pointer<Utf8>, Int32);
typedef _OpenDart = Pointer<Void> Function(Pointer<Utf8>, int);
typedef _WriteNative = Int32 Function(Pointer<Void>, Pointer<Uint8>, IntPtr);
typedef _WriteDart = int Function(Pointer<Void>, Pointer<Uint8>, int);
typedef _CloseNative = Int32 Function(Pointer<Void>);
typedef _CloseDart = int Function(Pointer<Void>);

/// Low-level FFI adapter for the Rust HTTP engine.
///
/// This adapter handles play URL requests and remote player streams when the
/// native library is packaged for the current target. Other API requests use
/// Dio.
abstract final class RustHttpEngine {
  // Statics are per isolate, so worker isolates build their own caches.
  static DynamicLibrary? _cachedLibrary;
  static DynamicLibrary get _library => _cachedLibrary ??= _openLibrary();

  static final Map<String, _JsonDart> _jsonFunctions = {};

  static _StringFreeDart? _cachedFree;
  static _StringFreeDart get _free => _cachedFree ??= _library
      .lookupFunction<_StringFreeNative, _StringFreeDart>(
        'pili_http_string_free',
      );

  static ({int port, String token})? _proxyEndpoint;

  /// Initializes the Rust runtime and HTTP client before the first request.
  ///
  /// Returns false when the optional native library is not packaged for the
  /// current platform or its initialization fails; callers should keep the
  /// Dart/Dio fallback available.
  static bool initialize() =>
      _guard(
        'pili_http_engine_init',
        () =>
            _library.lookupFunction<_InitializeNative, _InitializeDart>(
              'pili_http_engine_init',
            )() ==
            0,
      ) ??
      false;

  /// Whether the Rust cdylib is present and exports the expected C ABI.
  static bool get isAvailable =>
      _guard(
        'availability check',
        () => const [
          'pili_http_request',
          'pili_http_video_url',
          'pili_http_string_free',
          'pili_http_proxy_start',
          'pili_http_proxy_stop',
        ].every(_library.providesSymbol),
      ) ??
      false;

  /// Rewrites a remote media URL to the local Rust streaming proxy.
  ///
  /// Returns null when the native engine is unavailable; callers must retain
  /// the original URL as a safe fallback.
  static String? proxyUrl(
    String url, {
    Map<String, String> headers = const {},
  }) => _guard('pili_http_proxy_start', () {
    var endpoint = _proxyEndpoint;
    if (endpoint == null) {
      final start = _library
          .lookupFunction<_ProxyStartNative, _ProxyStartDart>(
            'pili_http_proxy_start',
          );
      // Resolve the deallocator before Rust allocates anything.
      final free = _free;
      final output = start();
      if (output == nullptr) return null;
      try {
        final decoded = jsonDecode(output.toDartString());
        if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
          return null;
        }
        endpoint = _proxyEndpoint = (
          port: decoded['port'] as int,
          token: decoded['token'] as String,
        );
      } finally {
        free(output);
      }
    }

    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: endpoint.port,
      path: '/stream/${endpoint.token}',
      queryParameters: {
        'url': url,
        'headers': base64Encode(utf8.encode(jsonEncode(headers))),
      },
    ).toString();
  });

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
    final decoded = _requireResponse(
      _invokeJson('pili_http_video_url', spec),
    );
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
  }) => _guard('pili_danmaku_select_track', () {
    final select = _library.lookupFunction<_SelectNative, _SelectDart>(
      'pili_danmaku_select_track',
    );
    return _withInput({
      'tracks': [
        for (final track in tracks)
          if (track == null) null else {'x': track.x, 'width': track.width},
      ],
      'view_width': viewWidth,
      'new_width': newWidth,
      'fixed_velocity': fixedVelocity,
    }, select);
  });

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
    // Prefer the binary ABI, which avoids base64 encoding the body.
    if (_library.providesSymbol('pili_http_request_binary') &&
        _library.providesSymbol('pili_http_bytes_free')) {
      return _binaryRequest(spec);
    }

    final decoded = _requireResponse(_invokeJson('pili_http_request', spec));
    return _response(decoded, base64Decode(decoded['body_base64'] as String));
  }

  static RustHttpResponse _binaryRequest(Map<String, Object?> spec) {
    final request = _library.lookupFunction<_BinaryNative, _BinaryDart>(
      'pili_http_request_binary',
    );
    final bytesFree = _library
        .lookupFunction<_BytesFreeNative, _BytesFreeDart>(
          'pili_http_bytes_free',
        );

    return using((arena) {
      final input = jsonEncode(spec).toNativeUtf8(allocator: arena);
      final outputLength = arena<IntPtr>();
      final output = request(input, outputLength);
      if (output == nullptr) {
        throw StateError('Rust HTTP engine returned a null response');
      }
      final length = outputLength.value;
      try {
        if (length < 4) {
          throw const FormatException('Invalid binary HTTP response');
        }
        // A view over native memory: it must not outlive bytesFree.
        final bytes = output.asTypedList(length);
        final metadataLength = ByteData.sublistView(
          bytes,
          0,
          4,
        ).getUint32(0, Endian.little);
        if (metadataLength > length - 4) {
          throw const FormatException('Invalid HTTP response metadata length');
        }
        final bodyOffset = 4 + metadataLength;
        final metadata = _requireResponse(
          jsonDecode(
            utf8.decode(Uint8List.sublistView(bytes, 4, bodyOffset)),
          ),
        );
        // Copy only the body into Dart-owned memory.
        return _response(
          metadata,
          Uint8List.fromList(Uint8List.sublistView(bytes, bodyOffset)),
        );
      } finally {
        bytesFree(output, length);
      }
    });
  }

  static RustHttpResponse _response(
    Map<String, dynamic> metadata,
    Uint8List body,
  ) {
    final headers =
        (metadata['headers'] as Map?)?.map(
          (key, value) => MapEntry(key.toString(), value.toString()),
        ) ??
        const <String, String>{};
    return RustHttpResponse(
      statusCode: metadata['status'] as int,
      url: metadata['url'] as String,
      headers: Map<String, String>.unmodifiable(headers),
      bodyBytes: body,
    );
  }

  /// Computes the size of files below [directory], excluding [exclude] when
  /// it is a direct child. Returns null if the Rust library is unavailable.
  static Future<int?> measureCacheDirectory(
    String directory, {
    String? exclude,
  }) => Isolate.run(() {
    final bytes = _tryJson('pili_cache_measure', {
      'path': directory,
      'exclude': ?exclude,
    })?['bytes'];
    return bytes is num ? bytes.toInt() : null;
  });

  /// Deletes direct children of [directory], preserving [exclude].
  static Future<bool> clearCacheDirectory(
    String directory, {
    String? exclude,
  }) => Isolate.run(
    () =>
        _tryJson('pili_cache_clear', {
          'path': directory,
          'exclude': ?exclude,
        }) !=
        null,
  );

  /// Start the native periodic cleanup task for old temporary files.
  /// The Rust task skips [exclude] and keeps files newer than [maxAge].
  static bool startCacheJanitor(
    String directory, {
    String? exclude,
    Duration maxAge = const Duration(days: 7),
    Duration interval = const Duration(hours: 24),
  }) =>
      _tryJson('pili_cache_janitor_start', {
        'path': directory,
        'exclude': ?exclude,
        'max_age_secs': maxAge.inSeconds,
        'interval_secs': interval.inSeconds,
      })?['ok'] ==
      true;

  /// Stop native background tasks before an orderly application shutdown.
  /// The process-wide Tokio runtime itself intentionally lives until process exit.
  static void shutdown() {
    _stop('pili_cache_janitor_stop');
    _stop('pili_http_proxy_stop');
    _proxyEndpoint = null;
  }

  static void _stop(String symbol) => _guard(
    symbol,
    () => _library.lookupFunction<_StopNative, _StopDart>(symbol)(),
  );

  /// Opens a Rust-owned file writer, returning null when the native library is
  /// unavailable. The caller must close the writer exactly once.
  static RustFileWriter? openFileWriter(String path, {required bool append}) =>
      _guard('pili_file_writer_open', () {
        final open = _library.lookupFunction<_OpenNative, _OpenDart>(
          'pili_file_writer_open',
        );
        final write = _library.lookupFunction<_WriteNative, _WriteDart>(
          'pili_file_writer_write',
        );
        final close = _library.lookupFunction<_CloseNative, _CloseDart>(
          'pili_file_writer_close',
        );
        return using((arena) {
          final handle = open(
            path.toNativeUtf8(allocator: arena),
            append ? 1 : 0,
          );
          return handle == nullptr
              ? null
              : RustFileWriter._(handle, write, close);
        });
      });

  /// Applies a playback lifecycle event using the Rust state machine.
  ///
  /// Returns the next status, or null when the native engine is unavailable.
  static String? processPlayerState({required String event}) {
    final status = _tryJson('pili_player_state_process', {
      'event': event,
    })?['status'];
    return status is String ? status : null;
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
  }) => _tryJson('pili_player_error_policy', {
    'event': event,
    'is_live': isLive,
    'is_network': isNetwork,
    'is_hls': isHls,
    'proxy_fallback': proxyFallback,
    'proxy_fallback_pending': proxyFallbackPending,
    'rust_available': true,
  });

  /// Applies Rust progress-event policy; null means use the Dart fallback.
  static Map<String, Object?>? processPlayerProgress({
    required int previousSeconds,
    required int positionMilliseconds,
    required bool isPlaying,
  }) => _tryJson('pili_player_progress_process', {
    'previous_seconds': previousSeconds,
    'position_milliseconds': positionMilliseconds,
    'is_playing': isPlaying,
  });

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
  }) => _tryJson('pili_player_heartbeat_policy', {
    'progress': progress,
    'event': event,
    'is_live': isLive,
    'enabled': enabled,
    'is_paused': isPaused,
    'is_manual': isManual,
    'is_completed': isCompleted,
    'near_end': nearEnd,
  });

  /// Resets Rust's heartbeat checkpoint after a seek or media change.
  static bool resetPlayerHeartbeat(int progress) =>
      _tryJson('pili_player_heartbeat_reset', {'progress': progress}) != null;

  /// Applies Rust player instance acquire/release lifecycle policy.
  static Map<String, Object?>? processPlayerLifecycle({
    required String event,
    bool forceClose = false,
  }) => _tryJson('pili_player_lifecycle_process', {
    'event': event,
    'force_close': forceClose,
  });

  /// Resolves the deterministic end-of-item action from the repeat setting.
  static String? processPlayerQueueCompletion(int repeatMode) {
    final action = _tryJson('pili_player_queue_completion', {
      'repeat_mode': repeatMode,
    })?['action'];
    return action is String ? action : null;
  }

  /// Builds a playback URI and HLS routing hint in the Rust player core.
  ///
  /// Returns null when the native engine is unavailable or rejects the input.
  static Map<String, Object?>? processPlayerMedia({
    required String video,
    String? audio,
    required bool onlyPlayAudio,
  }) => _tryJson('pili_player_media_process', {
    'video': video,
    'audio': audio,
    'only_play_audio': onlyPlayAudio,
  });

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
  }) => _tryJson('pili_player_media_plan', {
    'video': video,
    'audio': audio,
    'only_play_audio': onlyPlayAudio,
    'use_proxy': useProxy,
    'is_live': isLive,
    'headers': headers,
  });

  /// Calculates mpv cache options using the Rust playback engine.
  static Map<String, String>? processPlayerBufferOptions({
    required double bufferSizeMb,
    required double bufferSeconds,
    double playbackSpeed = 1,
    bool isLive = false,
    bool audioOnly = false,
    double liveBufferSizeMb = 0,
    double liveBufferSeconds = 0,
  }) => _tryJson('pili_player_buffer_options', {
    'buffer_size_mb': bufferSizeMb,
    'buffer_secs': bufferSeconds,
    'playback_speed': playbackSpeed,
    'is_live': isLive,
    'audio_only': audioOnly,
    'live_buffer_size_mb': liveBufferSizeMb,
    'live_buffer_secs': liveBufferSeconds,
  })?.map((key, value) => MapEntry(key, value.toString()));

  /// Runs [action], returning null (and logging) if anything fails.
  static T? _guard<T>(String operation, T? Function() action) {
    try {
      return action();
    } on Object catch (error, stackTrace) {
      developer.log(
        '$operation failed',
        name: 'RustHttpEngine',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Encodes [spec] into native memory that is freed after [action].
  static T _withInput<T>(
    Map<String, Object?> spec,
    T Function(Pointer<Utf8>) action,
  ) => using(
    (arena) => action(jsonEncode(spec).toNativeUtf8(allocator: arena)),
  );

  /// Calls a JSON export and releases the Rust-owned result. Throws on failure.
  static Object? _invokeJson(String symbol, Map<String, Object?> spec) {
    final function = _jsonFunctions[symbol] ??= _library
        .lookupFunction<_JsonNative, _JsonDart>(symbol);
    final free = _free;
    return _withInput(spec, (input) {
      final output = function(input);
      if (output == nullptr) {
        throw StateError('$symbol returned a null response');
      }
      try {
        return jsonDecode(output.toDartString());
      } finally {
        free(output);
      }
    });
  }

  static Map<String, dynamic> _requireResponse(Object? decoded) {
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid Rust HTTP engine response');
    }
    final error = decoded['error'];
    if (error != null) throw StateError(error.toString());
    return decoded;
  }

  /// Non-throwing variant of [_invokeJson] for calls with a Dart fallback.
  static Map<String, dynamic>? _tryJson(
    String symbol,
    Map<String, Object?> spec,
  ) => _guard(
    symbol,
    () => _requireResponse(_invokeJson(symbol, spec)),
  );

  static DynamicLibrary _openLibrary() {
    if (Platform.isIOS || Platform.isMacOS) {
      // Apple targets can statically link the Rust library into the app binary.
      return DynamicLibrary.process();
    }
    if (Platform.isAndroid) {
      return DynamicLibrary.open('libpiliplus_http_engine.so');
    }
    if (Platform.isLinux) {
      return _openBundled('lib/', 'libpiliplus_http_engine.so');
    }
    if (Platform.isWindows) {
      return _openBundled('', 'piliplus_http_engine.dll');
    }
    throw UnsupportedError('Rust HTTP engine is unsupported on this platform');
  }

  /// Prefers the copy shipped beside the executable over the system search path.
  static DynamicLibrary _openBundled(String folder, String name) {
    final executableDir = File(Platform.resolvedExecutable).parent.path;
    final bundled = File('$executableDir/$folder$name');
    return DynamicLibrary.open(bundled.existsSync() ? bundled.path : name);
  }
}

/// Owns a file handle opened by Rust and releases it on [close].
class RustFileWriter {
  RustFileWriter._(this._handle, this._write, this._close);

  Pointer<Void> _handle;
  final _WriteDart _write;
  final _CloseDart _close;

  // Reused across writes to avoid an allocation per chunk.
  Pointer<Uint8> _buffer = nullptr;
  int _capacity = 0;

  bool write(Uint8List bytes) {
    if (_handle == nullptr) return false;
    if (bytes.isEmpty) return true;
    if (bytes.length > _capacity) {
      _releaseBuffer();
      _buffer = calloc<Uint8>(bytes.length);
      _capacity = bytes.length;
    }
    _buffer.asTypedList(bytes.length).setAll(0, bytes);
    return _write(_handle, _buffer, bytes.length) == 0;
  }

  bool close() {
    final handle = _handle;
    if (handle == nullptr) return true;
    _handle = nullptr;
    _releaseBuffer();
    return _close(handle) == 0;
  }

  void _releaseBuffer() {
    if (_buffer != nullptr) calloc.free(_buffer);
    _buffer = nullptr;
    _capacity = 0;
  }
}