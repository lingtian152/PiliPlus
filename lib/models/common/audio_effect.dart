import 'dart:convert';

/// Built-in equalizer curves, ordered by [AudioEffectConfig.frequencies].
enum AudioEffectPreset {
  off('关闭', <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
  concert('演唱会', <double>[4, 3, 2, 0, -1, -1, 0, 2, 3, 4]),
  cinema('影院', <double>[5, 4, 2, 0, -2, -1, 1, 3, 5, 6]),
  vocal('人声', <double>[-2, -1, 0, 1, 3, 4, 3, 1, 0, -1]),
  bass('低音增强', <double>[6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
  treble('高音增强', <double>[0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
  custom('自定义', null);

  const AudioEffectPreset(this.label, this.gains);
  final String label;
  final List<double>? gains;
}

/// Shared settings for the real-time audio DSP chain.
class AudioEffectConfig {
  const AudioEffectConfig({
    this.preset = AudioEffectPreset.off,
    this.customGains = _flatGains,
    this.bassGain = 0,
    this.dynamicEnabled = true,
    this.dynamicMaxGain = 6,
    this.compressorEnabled = false,
    this.compressorThreshold = -18,
    this.compressorRatio = 3,
  });

  static const frequencies = <int>[
    31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000,
  ];
  static const _flatGains = <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

  final AudioEffectPreset preset;
  final List<double> customGains;
  final double bassGain;
  final bool dynamicEnabled;
  final double dynamicMaxGain;
  final bool compressorEnabled;
  final double compressorThreshold;
  final double compressorRatio;

  List<double> get gains => preset.gains ?? customGains;

  /// EQ-only filter chain, kept for compatibility with existing callers.
  String get filter {
    final filters = <String>[];
    for (var i = 0; i < frequencies.length; i++) {
      final gain = gains[i].clamp(-12.0, 12.0).toDouble();
      if (gain.abs() < 0.5) continue;
      filters.add(
        'equalizer=f=${frequencies[i]}:t=q:w=1:g=${gain.toStringAsFixed(1)}',
      );
    }
    return filters.join(',');
  }

  AudioEffectConfig copyWith({
    AudioEffectPreset? preset,
    List<double>? customGains,
    double? bassGain,
    bool? dynamicEnabled,
    double? dynamicMaxGain,
    bool? compressorEnabled,
    double? compressorThreshold,
    double? compressorRatio,
  }) => AudioEffectConfig(
    preset: preset ?? this.preset,
    customGains: customGains ?? this.customGains,
    bassGain: bassGain ?? this.bassGain,
    dynamicEnabled: dynamicEnabled ?? this.dynamicEnabled,
    dynamicMaxGain: dynamicMaxGain ?? this.dynamicMaxGain,
    compressorEnabled: compressorEnabled ?? this.compressorEnabled,
    compressorThreshold: compressorThreshold ?? this.compressorThreshold,
    compressorRatio: compressorRatio ?? this.compressorRatio,
  );

  Map<String, Object> toJson() => {
    'preset': preset.name,
    'custom': customGains,
    'bassGain': bassGain,
    'dynamicEnabled': dynamicEnabled,
    'dynamicMaxGain': dynamicMaxGain,
    'compressorEnabled': compressorEnabled,
    'compressorThreshold': compressorThreshold,
    'compressorRatio': compressorRatio,
  };

  factory AudioEffectConfig.fromJson(Object? raw) {
    if (raw is String && raw.isNotEmpty) {
      try {
        return AudioEffectConfig.fromJson(jsonDecode(raw));
      } on FormatException {
        return const AudioEffectConfig();
      }
    }
    if (raw is Map) {
      final preset = AudioEffectPreset.values.firstWhere(
        (item) => item.name == raw['preset'],
        orElse: () => AudioEffectPreset.off,
      );
      double number(String key, double fallback, double min, double max) {
        final value = raw[key];
        return value is num
            ? value.toDouble().clamp(min, max).toDouble()
            : fallback;
      }
      return AudioEffectConfig(
        preset: preset,
        customGains: _normalizeGains(raw['custom']),
        bassGain: number('bassGain', 0, -12, 12),
        dynamicEnabled: raw['dynamicEnabled'] != false,
        dynamicMaxGain: number('dynamicMaxGain', 6, 0, 18),
        compressorEnabled: raw['compressorEnabled'] == true,
        compressorThreshold: number('compressorThreshold', -18, -40, 0),
        compressorRatio: number('compressorRatio', 3, 1, 20),
      );
    }
    return const AudioEffectConfig();
  }

  static List<double> _normalizeGains(Object? raw) {
    final values = raw is List ? raw : const [];
    return List<double>.generate(frequencies.length, (index) {
      if (index >= values.length || values[index] is! num) return 0;
      return (values[index] as num).toDouble()
          .clamp(-12.0, 12.0).toDouble();
    });
  }
}
