import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/models/common/audio_effect.dart';
import 'package:PiliPlus/utils/audio_effect_store.dart';
import 'package:material_ui/material_ui.dart';

class AudioEffectPage extends StatefulWidget {
  const AudioEffectPage({super.key});

  @override
  State<AudioEffectPage> createState() => _AudioEffectPageState();
}

class _AudioEffectPageState extends State<AudioEffectPage> {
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
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('音频效果'),
        actions: [
          TextButton(
            onPressed: () {
              _store.reset();
              _apply(_store.config);
            },
            child: const Text('重置'),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: ViewSafeArea(
        child: ListView(
          padding: EdgeInsets.only(
            left: 14,
            right: 14,
            top: 6,
            bottom: MediaQuery.viewPaddingOf(context).bottom + 40,
          ),
          children: [
            Text(
              '均衡器会通过 mpv 的 af 滤镜链实时生效，可与音量均衡同时使用。',
              style: TextStyle(color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 18),
            Text('预设', style: theme.textTheme.titleMedium),
            const SizedBox(height: 10),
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
            const SizedBox(height: 10),
            Text(
              _presetDescription(_config.preset),
              style: TextStyle(color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 26),
            Row(
              children: [
                Text('自定义 EQ', style: theme.textTheme.titleMedium),
                const Spacer(),
                Text(
                  '±12 dB',
                  style: TextStyle(color: theme.colorScheme.outline),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < AudioEffectConfig.frequencies.length; i++)
              _EqBandSlider(
                frequency: _frequencyLabel(AudioEffectConfig.frequencies[i]),
                gain: gains[i],
                onChanged: (value) {
                  _store.setCustomGain(i, value);
                  _apply(_store.config);
                },
              ),
          ],
        ),
      ),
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
