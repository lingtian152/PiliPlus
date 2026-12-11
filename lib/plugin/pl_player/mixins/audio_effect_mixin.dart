import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:PiliPlus/models/video/play/url.dart' show Volume;
import 'package:PiliPlus/utils/audio_effect_store.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:media_kit/media_kit.dart' show Player;

enum AudioNormalization {
  disable('禁用'),
  // ref https://github.com/KRTirtho/spotube/commit/da10ab2e291d4ba4d3082b9a6ae535639fb8f1b7
  dynaudnorm('预设 dynaudnorm', 'dynaudnorm=g=5:f=250:r=0.9:p=0.5'),
  loudnorm('预设 loudnorm', 'loudnorm=I=-16:LRA=11:TP=-1.5'),
  custom('自定义参数'),
  ;

  final String title;
  final String param;
  const AudioNormalization(this.title, [this.param = '']);

  static String getTitleFromConfig(String config) => switch (config) {
    '0' => disable.title,
    '1' => dynaudnorm.title,
    '2' => loudnorm.title,
    _ => config,
  };

  static String getParamFromConfig(String config) => switch (config) {
    '0' => disable.param,
    '1' => dynaudnorm.param,
    '2' => loudnorm.param,
    _ => config,
  };

  static final loudnormRegExp = RegExp('loudnorm=([^,]+)');

  static String parse(Volume? volume, String param) {
    if (volume != null && volume.isNotEmpty) {
      return param.replaceFirstMapped(
        loudnormRegExp,
        (i) =>
            'loudnorm=${volume.format(
              Map.fromEntries(
                i.group(1)!.split(':').map((item) {
                  final parts = item.split('=');
                  return MapEntry(parts[0].toLowerCase(), num.parse(parts[1]));
                }),
              ),
            )}',
      );
    } else {
      return param.replaceFirst(
        loudnormRegExp,
        AudioNormalization.getParamFromConfig(Pref.fallbackNormalization),
      );
    }
  }
}

mixin AudioEffectMixin {
  late final _audioNormalization = Pref.audioNormalization;
  late final enableAudioNormalization =
      Platform.isAndroid && _audioNormalization != '0';
  late final _param = AudioNormalization.getParamFromConfig(
    _audioNormalization,
  );

  static const _kNormalizationKey = 'lavfi-complex';

  Player? _effectPlayer;
  double _effectVolume = 1.0;
  String? _afChain;
  bool _effectListenerAttached = false;

  Map<String, String>? audioFilterExtras(
    Volume? volume, {
    Map<String, String>? map,
  }) {
    if (!enableAudioNormalization ||
        AudioEffectStore.instance.config.dynamicEnabled) {
      return map;
    }
    var audioNormalization = AudioNormalization.parse(volume, _param);
    if (audioNormalization.isEmpty) return map;
    audioNormalization = '"[aid1] $audioNormalization [ao]"';
    if (map != null) {
      map[_kNormalizationKey] = audioNormalization;
      return map;
    }
    return {_kNormalizationKey: audioNormalization};
  }

  /// Applies the selected EQ and the >100% volume limiter to [player].
  ///
  /// Both live in mpv's `af` chain, so they are rebuilt as one filter string:
  /// `equalizer=...,alimiter=...`. Calling this again with a different volume
  /// only updates the filter when the chain actually changes.
  Future<void> setVolumeCapped(Player? player, double volume) async {
    assert(volume >= 0);
    if (player == null) return;

    if (!identical(_effectPlayer, player)) {
      _effectPlayer = player;
      _afChain = null;
    }
    _effectVolume = volume;
    if (!_effectListenerAttached) {
      AudioEffectStore.instance.addListener(_onAudioEffectChanged);
      _effectListenerAttached = true;
    }
    await _applyAudioFilters();
  }

  void _onAudioEffectChanged() {
    _applyAudioFilters().catchError((Object _) {});
  }

  /// Build a real FFmpeg filter graph inside mpv's lavfi wrapper.
  /// dynaudnorm analyzes rolling audio windows and continuously adjusts gain.
  Future<void> _applyAudioFilters() async {
    final player = _effectPlayer;
    if (player == null) return;

    final config = AudioEffectStore.instance.config;
    final filters = <String>[
      if (config.filter.isNotEmpty) config.filter,
      if (config.bassGain.abs() >= 0.5)
        'bass=g=${config.bassGain.toStringAsFixed(1)}:f=100:w=0.5',
    ];
    final lavfi = <String>[];
    if (config.compressorEnabled) {
      final threshold = math.pow(10, config.compressorThreshold / 20);
      lavfi.add(
        'acompressor=threshold=${threshold.toStringAsFixed(5)}'
        ':ratio=${config.compressorRatio.toStringAsFixed(1)}'
        ':attack=20:release=250:makeup=1',
      );
    }
    if (config.dynamicEnabled) {
      // Three Linkwitz-Riley bands: bass (<180 Hz), body (180-4 kHz),
      // and presence/treble (>4 kHz). Commas inside mcompand's points
      // syntax are escaped for the FFmpeg filtergraph parser.
      lavfi.add(
        r"mcompand='0.01\,0.12 6 -80/-80\,-24/-18\,0/-3 180 | "
        r"0.005\,0.10 6 -80/-80\,-20/-15\,0/-3 4000 | "
        r"0.003\,0.06 6 -80/-80\,-18/-14\,0/-2 22000'",
      );
      lavfi.add(
        'dynaudnorm=framelen=500:gausssize=31:peak=0.95'
        ':maxgain=${math.pow(10, config.dynamicMaxGain / 20).toStringAsFixed(2)}'
        ':targetrms=0.25:coupling=1:correctdc=1',
      );
    }

    final boost = _boostAf(_effectVolume);
    if (boost != null) {
      lavfi.add(
        'alimiter=level_in=${_boostLinearGain(_effectVolume).toStringAsFixed(3)}'
        ':limit=0.95:level=0',
      );
    } else if (config.dynamicEnabled ||
        config.compressorEnabled ||
        config.filter.isNotEmpty ||
        config.bassGain > 0) {
      lavfi.add('alimiter=limit=0.95:level=0');
    }
    if (lavfi.isNotEmpty) {
      filters.add('lavfi=[${lavfi.join(',')}]');
    }

    final chain = filters.join(',');
    AudioEffectDebug.update(chain: chain, volume: _effectVolume);
    if (kDebugMode) {
      debugPrint(
        '[AudioEffect] af=$chain volume=${_effectVolume.toStringAsFixed(2)} '
        'normalization=${Pref.audioNormalization}',
      );
    }

    try {
      if (chain.isEmpty) {
        if (_afChain != null) {
          await player.setProperty('af', '');
          _afChain = null;
        }
      } else if (_afChain != chain) {
        await player.setProperty('af', chain);
        _afChain = chain;
      }
      await player.setVolume(boost == null ? _effectVolume * 100 : 100);
    } on Object {
      // The player may already have been disposed.
    }
  }

  static double _boostLinearGain(double volume) {
    if (volume <= 1) return 1;
    final db = 30 * math.log(volume) / math.ln10;
    return math.pow(10, db / 20).toDouble();
  }

  static String? _boostAf(double volume) =>
      volume > 1 ? 'alimiter=limit=0.95:level=0' : null;

  /// Stops listening to global EQ changes. Call from controller disposal.
  void unbindAudioEffect() {
    if (_effectListenerAttached) {
      AudioEffectStore.instance.removeListener(_onAudioEffectChanged);
      _effectListenerAttached = false;
    }
    _effectPlayer = null;
    _afChain = null;
  }

  /// [volume] > 1.0 时返回防削波的增益滤镜串，否则返回 null。
  ///
  /// level=0 关闭 alimiter 的自动电平（不做归一化），limit=1 即 0dBFS。
  static String? _boostAf(double volume) {
    if (volume <= 1.0) return null;
    // mpv 的音量是三次方曲线：gain = v^3
    final db = (60 * math.log(volume) / math.ln10).round() / 2;
    final gain = math.pow(10, db / 20).toDouble();
    return 'alimiter=level_in=${gain.toStringAsFixed(3)}:limit=1:level=0';
  }
}
