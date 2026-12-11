import 'package:PiliPlus/models/common/audio_effect.dart';
import 'package:PiliPlus/utils/audio_effect_store.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class AudioEffectPanel extends StatefulWidget {
  const AudioEffectPanel({super.key, this.showDebug = false});
  final bool showDebug;

  @override
  State<AudioEffectPanel> createState() => _AudioEffectPanelState();
}

class _AudioEffectPanelState extends State<AudioEffectPanel> {
  final _store = AudioEffectStore.instance;
  late AudioEffectConfig _config = _store.config;

  void _apply(AudioEffectConfig config) => setState(() => _config = config);

  String _presetDescription(AudioEffectPreset preset) => switch (preset) {
    AudioEffectPreset.off => '关闭均衡器，保持原始声音',
    AudioEffectPreset.concert => '增强低频和高频，突出空间感与临场感',
    AudioEffectPreset.cinema => '强化低频和高频，适合电影与对白',
    AudioEffectPreset.vocal => '提升中频，让人声和对白更清晰',
    AudioEffectPreset.bass => '增强低频，适合鼓点和电子乐',
    AudioEffectPreset.treble => '增强高频，让声音细节更明亮',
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
        14, 14, 14, MediaQuery.viewPaddingOf(context).bottom + 30,
      ),
      children: [
        Row(
          children: [
            Text('智能动态音频引擎', style: theme.textTheme.titleMedium),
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
          '实时分析音频窗口，自动调整响度；可叠加压缩、均衡和峰值保护。',
          style: TextStyle(color: theme.colorScheme.outline),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('智能动态响度'),
          subtitle: const Text('实时分析短时音频电平，自动补偿音量变化'),
          value: _config.dynamicEnabled,
          onChanged: (value) {
            _store.setDynamicEnabled(value);
            _apply(_store.config);
          },
        ),
        if (_config.dynamicEnabled)
          _ValueSlider(
            label: '自动增益范围',
            value: _config.dynamicMaxGain,
            min: 0,
            max: 18,
            suffix: 'dB',
            onChanged: (value) {
              _store.setDynamicMaxGain(value);
              _apply(_store.config);
            },
          ),
        const SizedBox(height: 18),
        Text('均衡器预设', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: AudioEffectPreset.values.map((preset) => ChoiceChip(
            label: Text(preset.label),
            selected: _config.preset == preset,
            onSelected: (_) {
              _store.setPreset(preset);
              _apply(_store.config);
            },
          )).toList(),
        ),
        const SizedBox(height: 8),
        Text(_presetDescription(_config.preset),
          style: TextStyle(color: theme.colorScheme.outline)),
        const SizedBox(height: 18),
        Row(
          children: [
            Text('10 段均衡器', style: theme.textTheme.titleMedium),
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
        const Divider(height: 28),
        Text('低音增强', style: theme.textTheme.titleMedium),
        _ValueSlider(
          label: '低频增益',
          value: _config.bassGain,
          min: -12,
          max: 12,
          suffix: 'dB',
          onChanged: (value) {
            _store.setBassGain(value);
            _apply(_store.config);
          },
        ),
        const Divider(height: 28),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('动态压缩器'),
          subtitle: const Text('收敛过大的音量差异，让小声音更容易听清'),
          value: _config.compressorEnabled,
          onChanged: (value) {
            _store.setCompressorEnabled(value);
            _apply(_store.config);
          },
        ),
        if (_config.compressorEnabled) ...[
          _ValueSlider(
            label: '压缩阈值',
            value: _config.compressorThreshold,
            min: -40,
            max: 0,
            suffix: 'dB',
            onChanged: (value) {
              _store.setCompressorThreshold(value);
              _apply(_store.config);
            },
          ),
          _ValueSlider(
            label: '压缩比率',
            value: _config.compressorRatio,
            min: 1,
            max: 20,
            suffix: ':1',
            onChanged: (value) {
              _store.setCompressorRatio(value);
              _apply(_store.config);
            },
          ),
        ],
        if (widget.showDebug) ...[
          const Divider(height: 28),
          Row(
            children: [
              Text('运行时调试', style: theme.textTheme.titleMedium),
              const Spacer(),
              IconButton(
                tooltip: '复制调试信息',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: AudioEffectDebug.summary));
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
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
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
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 52, child: Text(frequency,
        style: Theme.of(context).textTheme.bodySmall)),
      Expanded(child: Slider(
        value: gain, min: -12, max: 12, divisions: 48,
        label: '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(1)} dB',
        onChanged: onChanged,
      )),
      SizedBox(width: 62, child: Text(
        '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(1)} dB',
        textAlign: TextAlign.end,
        style: Theme.of(context).textTheme.bodySmall,
      )),
    ],
  );
}

class _ValueSlider extends StatelessWidget {
  const _ValueSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.suffix,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String suffix;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(children: [
        Expanded(child: Text(label)),
        Text('${value.toStringAsFixed(1)} $suffix',
          style: Theme.of(context).textTheme.bodySmall),
      ]),
      Slider(
        value: value, min: min, max: max, divisions: ((max - min) * 2).round(),
        onChanged: onChanged,
      ),
    ],
  );
}
