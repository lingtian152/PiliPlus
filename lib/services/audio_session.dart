import 'dart:async' show StreamSubscription;

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:audio_session/audio_session.dart';

class AudioSessionHandler {
  late final AudioSession _session;
  late final Future<void> _initFuture;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _shouldResume = false;
  bool _disposed = false;

  Future<bool> setActive(bool active) async {
    await _initFuture;
    if (_disposed) return false;
    return _session.setActive(active);
  }

  AudioSessionHandler() {
    _initFuture = initSession();
  }

  Future<void> initSession() async {
    _session = await AudioSession.instance;
    await _session.configure(const AudioSessionConfiguration.music());
    if (_disposed) return;

    _subscriptions
      ..add(_session.interruptionEventStream.listen(_onInterrupted))
      // 耳机拔出暂停
      ..add(_session.becomingNoisyEventStream.listen((_) {
        if (_disposed) return;
        videoPlayerServiceHandler?.onPause?.call() ??
            PlPlayerController.pauseIfExists();
      }));
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await _initFuture;
    } catch (_) {
      // Initialization may fail when the platform audio session is unavailable.
    }
    // Release the platform audio focus before dropping our event listeners.
    try {
      await _session.setActive(false);
    } catch (_) {
      // The platform may already be tearing down the audio session.
    }

    final subscriptions = List<StreamSubscription<dynamic>>.of(_subscriptions);
    _subscriptions.clear();
    await Future.wait(
      subscriptions.map((subscription) async {
        try {
          await subscription.cancel();
        } catch (_) {
          // Continue releasing the remaining subscriptions.
        }
      }),
    );
    _shouldResume = false;
  }

  void _onInterrupted(AudioInterruptionEvent event) {
    if (_disposed) return;
    if (event.begin) {
      final player = PlPlayerController.instance;
      switch (event.type) {
        case .duck:
          if (player != null && player.playerStatus.isPlaying) {
            player.setVolume(player.volume.value * 0.5, showIndicator: false);
          }
        case .pause:
        case .unknown:
          final isAudioPlaying = videoPlayerServiceHandler?.isPlaying;
          if (isAudioPlaying != null) {
            if (isAudioPlaying()) {
              _shouldResume = true;
              videoPlayerServiceHandler?.onPause?.call();
            }
          } else if (player != null && player.playerStatus.isPlaying) {
            _shouldResume = true;
            player.pause(isInterrupt: true);
          }
      }
    } else {
      switch (event.type) {
        case .duck:
          final player = PlPlayerController.instance;
          player?.setVolume(player.volume.value * 2, showIndicator: false);
        case .pause:
          if (_shouldResume) {
            _shouldResume = false;
            videoPlayerServiceHandler?.onPlay?.call() ??
                PlPlayerController.instance?.play();
          }
        case .unknown:
      }
    }
  }
}
