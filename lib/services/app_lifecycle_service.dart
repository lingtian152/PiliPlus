import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/rust_http_engine.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;

/// Owns app-level shutdown coordination.
///
/// Best effort only: force-stops and OS kills may bypass these callbacks.
class ApplicationLifecycleService with WidgetsBindingObserver {
  ApplicationLifecycleService._();

  static final instance = ApplicationLifecycleService._();

  static const _stepTimeout = Duration(seconds: 2);

  bool _registered = false;
  Future<void>? _shutdownFuture;

  /// Call once the Flutter binding is initialized. Safe to call repeatedly.
  void register() {
    if (_registered) return;
    _registered = true;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached &&
        !Pref.continuePlayInBackground) {
      unawaited(shutdown());
    }
  }

  /// An explicit exit request cleans up even if background playback is on.
  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await shutdown();
    return AppExitResponse.exit;
  }

  /// Concurrent and repeated calls share the same shutdown.
  Future<void> shutdown() => _shutdownFuture ??= _shutdown();

  // Order matters: the player may still use HTTP and audio services.
  Future<void> _shutdown() async {
    await _runStep(
      'player',
      () => PlPlayerController.instance?.shutdownForAppExit(),
    );
    await _runStep('HTTP', () => Request.dispose());
    await _runStep('audio session', () => disposeAudioSessionHandler());
    await _runStep('Rust engine', () => RustHttpEngine.shutdown());
  }

  Future<void> _runStep(String name, FutureOr<void> Function() action) async {
    try {
      await Future<void>.sync(action).timeout(_stepTimeout);
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('$name shutdown failed: $error\n$stackTrace');
      }
    }
  }
}