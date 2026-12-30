import 'dart:async';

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
/// This is a best-effort graceful-shutdown hook. Mobile force-stop, process
/// termination and OS kills may bypass Flutter lifecycle callbacks entirely.
class ApplicationLifecycleService with WidgetsBindingObserver {
  ApplicationLifecycleService._();

  static final instance = ApplicationLifecycleService._();

  bool _shutdownStarted = false;
  bool _registered = false;

  /// Register once after the app has initialized its platform bindings.
  void register() {
    if (_registered) return;
    _registered = true;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.detached ||
        Pref.continuePlayInBackground ||
        _shutdownStarted) {
      return;
    }

    _shutdownStarted = true;
    unawaited(_shutdown());
  }

  Future<void> _shutdown() async {
    // Keep the order explicit: the player may still use HTTP and audio services.
    try {
      await PlPlayerController.instance?.shutdownForAppExit();
    } catch (error) {
      if (kDebugMode) debugPrint('player shutdown failed: $error');
    }

    try {
      await Request.dispose();
    } catch (error) {
      if (kDebugMode) debugPrint('HTTP shutdown failed: $error');
    }

    try {
      await disposeAudioSessionHandler();
    } catch (error) {
      if (kDebugMode) debugPrint('audio session shutdown failed: $error');
    }

    RustHttpEngine.shutdown();
  }
}
