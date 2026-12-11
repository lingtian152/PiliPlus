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

  /// 解析 `k=v:k=v`，忽略格式错误或非数字的项，避免抛异常。
  static Map<String, num> _parseOptions(String raw) {
    final result = <String, num>{};
    for (final item in raw.split(':')) {
      final idx = item.indexOf('=');
      if (idx <= 0) continue;
      final value = num.tryParse(item.substring(idx + 1).trim());
      if (value == null) continue;
      result[item.substring(0, idx).trim().toLowerCase()] = value;
    }
    return result;
  }

  static String parse(Volume? volume, String param) {
    if (volume != null && volume.isNotEmpty) {
      return param.replaceFirstMapped(
        loudnormRegExp,
        (m) => 'loudnorm=${volume.format(_parseOptions(m.group(1)!))}',
      );
    }
    return param.replaceFirst(
      loudnormRegExp,
      getParamFromConfig(Pref.fallbackNormalization),
    );
  }
}

mixin AudioEffectMixin {
  late final _audioNormalization = Pref.audioNormalization;
  late final enableAudioNormalization =
      Platform.isAndroid && _audioNormalization != '0';
  late final _param =
      AudioNormalization.getParamFromConfig(_audioNormalization);

  static const _kNormalizationKey = 'lavfi-complex';

  // FFmpeg 参数合法范围，越界会导致 mpv 拒绝整条 af（静音）
  static const _minCompressorThreshold = 0.000976563;
  static const _limiterCeiling = 0.95;

  Player? _effectPlayer;
  double _effectVolume = 1.0;
  String? _afChain;
  bool _effectListenerAttached = false;

  /// 每次应用/解绑递增，用于丢弃过期的异步结果。
  int _applyGeneration = 0;

  Map<String, String>? audioFilterExtras(
    Volume? volume, {
    Map<String, String>? map,
  }) {
    if (!enableAudioNormalization ||
        AudioEffectStore.instance.config.dynamicEnabled) {
      return map;
    }
    final param = AudioNormalization.parse(volume, _param);
    if (param.isEmpty) return map;
    return (map ?? <String, String>{})
      ..[_kNormalizationKey] = '"[aid1] $param [ao]"';
  }

  /// 将 EQ / 压缩 / 动态归一化 / >100% 音量限幅 统一写入 mpv 的 `af`。
  /// 仅在滤镜串实际变化时才更新 `af`。
  Future<void> setVolumeCapped(Player? player, double volume) {
    if (player == null) return Future.value();
    if (volume.isNaN || volume < 0) volume = 0;

    if (!identical(_effectPlayer, player)) {
      _effectPlayer = player;
      _afChain = null;
    }
    _effectVolume = volume;
    if (!_effectListenerAttached) {
      AudioEffectStore.instance.addListener(_onAudioEffectChanged);
      _effectListenerAttached = true;
    }
    return _applyAudioFilters();
  }

  void _onAudioEffectChanged() {
    _applyAudioFilters().catchError((Object _) {});
  }

  String _buildChain() {
    final config = AudioEffectStore.instance.config;
    final hasBass = config.bassGain.abs() >= 0.5;

    final filters = <String>[
      if (config.filter.isNotEmpty) config.filter,
      if (hasBass) 'bass=g=${config.bassGain.toStringAsFixed(1)}:f=100:w=0.5',
    ];

    final lavfi = <String>[];
    if (config.compressorEnabled) {
      final threshold = math
          .pow(10, config.compressorThreshold / 20)
          .toDouble()
          .clamp(_minCompressorThreshold, 1.0);
      lavfi.add(
        'acompressor=threshold=${threshold.toStringAsFixed(5)}'
        ':ratio=${config.compressorRatio.clamp(1, 20).toStringAsFixed(1)}'
        ':attack=20:release=250:makeup=1',
      );
    }
    if (config.dynamicEnabled) {
      final maxGain = math
          .pow(10, config.dynamicMaxGain / 20)
          .toDouble()
          .clamp(1.0, 100.0);
      // 延迟 ≈ framelen × gausssize / 2 ≈ 100ms × 15 / 2 ≈ 0.75s
      // 原参数 (500ms × 31) 约 7.75s，会导致长时间无声、seek 后无声
      lavfi.add(
        'dynaudnorm=framelen=100:gausssize=15:peak=0.95'
        ':maxgain=${maxGain.toStringAsFixed(2)}'
        ':targetrms=0.25:coupling=1:correctdc=0',
      );
    }

    // 开启动态调整时不做 >100% 增益，避免音量变化导致 af 重建、
    // dynaudnorm 反复重新缓冲。
    final boostGain =
        config.dynamicEnabled ? 1.0 : _boostLinearGain(_effectVolume);
    if (boostGain > 1) {
      lavfi.add(
        'alimiter=level_in=${boostGain.toStringAsFixed(3)}'
        ':limit=$_limiterCeiling:level=0',
      );
    } else if (config.dynamicEnabled ||
        config.compressorEnabled ||
        config.filter.isNotEmpty ||
        (hasBass && config.bassGain > 0)) {
      lavfi.add('alimiter=limit=$_limiterCeiling:level=0');
    }

    if (lavfi.isNotEmpty) filters.add('lavfi=[${lavfi.join(',')}]');
    return filters.join(',');
  }

  Future<void> _applyAudioFilters() async {
    final player = _effectPlayer;
    if (player == null) return;

    final generation = ++_applyGeneration;
    final volume = _effectVolume;
    final config = AudioEffectStore.instance.config;
    final boosted = !config.dynamicEnabled && volume > 1.0;
    final chain = _buildChain();

    AudioEffectDebug.update(chain: chain, volume: volume);
    if (kDebugMode) {
      debugPrint(
        '[AudioEffect] af=$chain volume=${volume.toStringAsFixed(2)} '
        'normalization=$_audioNormalization',
      );
    }

    bool isStale() =>
        generation != _applyGeneration || !identical(player, _effectPlayer);

    try {
      final target = chain.isEmpty ? null : chain;
      if (_afChain != target) {
        player.setProperty('af', chain); // 同步调用，不能 await
        _afChain = target;
      }
      if (isStale()) return;
      await player.setVolume(boosted ? 100 : math.min(volume, 1.0) * 100);
    } on Object catch (e) {
      // 播放器可能已被释放；清空缓存以便下次重试
      if (!isStale()) _afChain = null;
      if (kDebugMode) debugPrint('[AudioEffect] apply failed: $e');
    }
  }

  /// 音量 > 1 时的线性增益（v^1.5，比 mpv 的 v^3 曲线更柔和）；
  /// 音量 <= 1 返回 1。
  static double _boostLinearGain(double volume) {
    if (volume <= 1) return 1;
    return math.pow(volume, 1.5).toDouble();
  }

  /// 停止监听全局音效变更。在 controller dispose 时调用。
  void unbindAudioEffect() {
    if (_effectListenerAttached) {
      AudioEffectStore.instance.removeListener(_onAudioEffectChanged);
      _effectListenerAttached = false;
    }
    _applyGeneration++; // 让进行中的应用失效
    _effectPlayer = null;
    _afChain = null;
  }
}