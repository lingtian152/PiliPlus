import 'package:PiliPlus/models/common/audio_effect.dart';
import 'package:PiliPlus/utils/audio_effect_store.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class AudioEffectPanel extends StatefulWidget {
  const AudioEffectPanel({
    super.key,
    this.showDebug = false,
  });

  final bool showDebug;

  @override
  State<AudioEffectPanel> createState() => _AudioEffectPanelState();
}

class _AudioEffectPanelState extends State<AudioEffectPanel> {
  final _store = AudioEffectStore.instance;
  late AudioEffectConfig _config = _store.config;

  void _apply(AudioEffectConfig config) {
    setState(() => _config = config);
  }

  String _presetDescription(AudioEffectPreset preset) => switch (preset) {
    AudioEffectPreset.off => '关闭均衡器，保持原始声音',
    AudioEffectPreset.concert => '增强低频和高频，突出空间感与临场感',
    AudioEffectPreset.cinema => '强化低频和高频，压低中频，适合电影对白与爆炸声',
    AudioEffectPreset.vocal => '提升中频，让人声和对白更清晰',
    AudioEffectPreset.bass => '增强低频，适合电子、嘻哈和鼓点明显的音乐',
    AudioEffectPreset.treble => '增强高频，让弦乐和细节更明亮',
    AudioEffectPreset.custom => '手动调节 10 段均衡器',
  };

  String _frequencyLabel(int frequency) =>
      frequency < 1000 ? '${frequency}Hz' : '${frequency ~/ 1000}kHz';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gains = _config.gains;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        14,
        14,
        14,
        MediaQuery.viewPaddingOf(context).bottom + 30,
      ),
      children: [
        Row(
          children: [
            Text('音频效果', style: theme.textTheme.titleMedium),
            const Spacer(),
            TextButton(
              onPressed: () {
                _store.reset();
                _apply(_store.config);
              },
              child: const Text('重置'),
            ),
          ],
        ),
        Text(
          '均衡器通过 mpv 音频滤镜生效；智能 EQ 使用兼容性更高的自动音色曲线，可与手动预设叠加。',
          style: TextStyle(color: theme.colorScheme.outline),
        ),
        const SizedBox(height: 16),
        Text('预设', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: AudioEffectPreset.values
              .map(
                (preset) => ChoiceChip(
                  label: Text(preset.label),
                  selected: _config.preset == preset,
                  onSelected: (_) {
                    _store.setPreset(preset);
                    _apply(_store.config);
                  },
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 8),
        Text(
          _presetDescription(_config.preset),
          style: TextStyle(color: theme.colorScheme.outline),
        ),
        const SizedBox(height: 18),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('智能 EQ'),
          subtitle: const Text(
            '根据强度自动调整低频、中频和高频曲线；不会识别歌曲类型或改变音轨。',
          ),
          value: _config.smartEnabled,
          onChanged: (value) {
            _store.setSmartEnabled(value);
            _apply(_store.config);
          },
        ),
        if (_config.smartEnabled) ...[
          Row(
            children: [
              Text('智能强度', style: theme.textTheme.titleSmall),
              const Spacer(),
              Text(
                '${(_config.smartStrength * 100).round()}%',
                style: TextStyle(color: theme.colorScheme.outline),
              ),
            ],
          ),
          Slider(
            value: _config.smartStrength,
            min: 0.1,
            max: 1.0,
            divisions: 18,
            label: '${(_config.smartStrength * 100).round()}%',
            onChanged: (value) {
              _store.setSmartStrength(value);
              _apply(_store.config);
            },
          ),
          Text(
            '强度越高，自动音色修正幅度越大；建议从 55% 开始。',
            style: TextStyle(color: theme.colorScheme.outline),
          ),
        ],
        const SizedBox(height: 22),
        Row(
          children: [
            Text('自定义 EQ', style: theme.textTheme.titleMedium),
            const Spacer(),
            Text('±12 dB', style: TextStyle(color: theme.colorScheme.outline)),
          ],
        ),
        for (var i = 0; i < AudioEffectConfig.frequencies.length; i++)
          _EqBandSlider(
            frequency: _frequencyLabel(AudioEffectConfig.frequencies[i]),
            gain: gains[i],
            onChanged: (value) {
              _store.setCustomGain(i, value);
              _apply(_store.config);
            },
          ),
        if (widget.showDebug) ...[
          const SizedBox(height: 22),
          Row(
            children: [
              Text('调试信息', style: theme.textTheme.titleMedium),
              const Spacer(),
              IconButton(
                tooltip: '复制调试信息',
                onPressed: () {
                  Clipboard.setData(
                    ClipboardData(text: AudioEffectDebug.summary),
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已复制音频调试信息')),
                  );
                },
                icon: const Icon(Icons.copy, size: 18),
              ),
            ],
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(
              AudioEffectDebug.summary,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _EqBandSlider extends StatelessWidget {
  const _EqBandSlider({
    required this.frequency,
    required this.gain,
    required this.onChanged,
  });

  final String frequency;
  final double gain;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        SizedBox(
          width: 52,
          child: Text(frequency, style: theme.textTheme.bodySmall),
        ),
        Expanded(
          child: Slider(
            value: gain,
            min: -12,
            max: 12,
            divisions: 48,
            label: '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(1)} dB',
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 62,
          child: Text(
            '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(1)} dB',
            textAlign: TextAlign.end,
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
