import 'dart:convert';

/// Built-in EQ curves. The gain list is ordered by [AudioEffectConfig.frequencies].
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

/// Persisted 10-band equalizer configuration.
class AudioEffectConfig {
  const AudioEffectConfig({
    this.preset = AudioEffectPreset.off,
    this.customGains = _flatGains,
    this.smartEnabled = false,
    this.smartStrength = 0.55,
  });

  static const frequencies = <int>[
    31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000,
  ];

  static const _flatGains = <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  static const _smartGains = <double>[
    0, 0, 1.2, 0.7, 0.2, -0.3, -0.6, -0.2, 1, 0.5,
  ];

  final AudioEffectPreset preset;
  final List<double> customGains;
  final bool smartEnabled;
  final double smartStrength;

  List<double> get gains => preset.gains ?? customGains;

  /// Builds the EQ chain with the same gain composition as the Rust engine.
  String get filter {
    final filters = <String>[];
    final manualGains = gains;
    final smartScale = smartEnabled
        ? (smartStrength.isFinite
              ? smartStrength.clamp(0.1, 1.0).toDouble()
              : 0.55)
        : 0.0;
    final threshold = smartEnabled ? 0.05 : 0.5;
    for (var i = 0; i < frequencies.length; i++) {
      final rawGain = i < manualGains.length ? manualGains[i] : 0.0;
      if (!rawGain.isFinite) continue;
      final gain = (rawGain + _smartGains[i] * smartScale)
          .clamp(-12.0, 12.0)
          .toDouble();
      if (gain.abs() < threshold) continue;
      filters.add(
        'equalizer=f=${frequencies[i]}:t=q:w=1:g=${gain.toStringAsFixed(1)}',
      );
    }
    return filters.join(',');
  }

  AudioEffectConfig copyWith({
    AudioEffectPreset? preset,
    List<double>? customGains,
    bool? smartEnabled,
    double? smartStrength,
  }) {
    return AudioEffectConfig(
      preset: preset ?? this.preset,
      customGains: customGains ?? this.customGains,
      smartEnabled: smartEnabled ?? this.smartEnabled,
      smartStrength: smartStrength ?? this.smartStrength,
    );
  }

  Map<String, Object> toJson() => {
    'preset': preset.name,
    'custom': customGains,
    'smart': smartEnabled,
    'smartStrength': smartStrength,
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
      final rawStrength = raw['smartStrength'];
      return AudioEffectConfig(
        preset: preset,
        customGains: _normalizeGains(raw['custom']),
        smartEnabled: raw['smart'] == true,
        smartStrength: rawStrength is num
            ? rawStrength.toDouble().clamp(0.1, 1.0).toDouble()
            : 0.55,
      );
    }
    return const AudioEffectConfig();
  }

  static List<double> _normalizeGains(Object? raw) {
    final values = raw is List ? raw : const [];
    return List<double>.generate(frequencies.length, (index) {
      if (index >= values.length) return 0;
      final value = values[index];
      if (value is! num) return 0;
      return value.toDouble().clamp(-12.0, 12.0).toDouble();
    });
  }
}
