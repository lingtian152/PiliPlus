import 'package:PiliPlus/audio_effect/audio_effect.dart';
import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

class AudioEffectPanel extends StatefulWidget {
  const AudioEffectPanel({super.key, this.showDebug = false});

  final bool showDebug;

  @override
  State<AudioEffectPanel> createState() => _AudioEffectPanelState();
}

class _AudioEffectPanelState extends State<AudioEffectPanel> {
  final _store = AudioEffectStore.instance;
  late AudioEffectConfig _config = _store.config;

  void _refresh() => setState(() => _config = _store.config);

  String get _description => switch (_config.preset) {
    AudioEffectPreset.off => '保持原始声音',
    AudioEffectPreset.concert => '模拟场馆混响与宽声场',
    AudioEffectPreset.cinema => '模拟影厅环绕与动态响度',
    AudioEffectPreset.vocal => '提升中频，人声更清晰',
    AudioEffectPreset.bass => '增强低频',
    AudioEffectPreset.treble => '增强高频细节',
    AudioEffectPreset.custom => '手动调节 10 段均衡器',
  };

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final gains = _config.gains;
    final muted = TextStyle(fontSize: 12, color: p.textSecondary);

    Widget pill(String text, bool selected, VoidCallback onTap) => Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? p.primary : p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? p.primary : p.divider),
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? p.onPrimary : p.text,
            ),
          ),
        ),
      ),
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.viewPaddingOf(context).bottom + 24,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '均衡器',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('${_config.preset.label} · $_description', style: muted),
                ],
              ),
            ),
            pill('重置', false, () {
              _store.reset();
              _refresh();
            }),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in AudioEffectPreset.values)
              pill(preset.label, _config.preset == preset, () {
                _store.setPreset(preset);
                _refresh();
              }),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          height: 300,
          padding: const EdgeInsets.fromLTRB(6, 14, 6, 10),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.divider),
          ),
          child: Row(
            children: [
              for (final (i, f) in AudioEffectConfig.frequencies.indexed)
                Expanded(
                  child: _EqBand(
                    label: f < 1000 ? '$f' : '${f ~/ 1000}k',
                    gain: gains[i].clamp(-12.0, 12.0),
                    onChanged: (value) {
                      _store.setCustomGain(i, value);
                      _refresh();
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text('范围 ±12 dB，频率单位 Hz。双击单段归零。', style: muted),
        if (widget.showDebug) ...[
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerLeft,
            child: pill('复制调试信息', false, () {
              Clipboard.setData(ClipboardData(text: AudioEffectDebug.summary));
              SmartDialog.showToast('已复制音频调试信息');
            }),
          ),
          const SizedBox(height: 8),
          Text(AudioEffectDebug.summary, style: muted),
        ],
      ],
    );
  }
}

/// 竖向频段滑杆：上下拖动或点按调节，步进 0.5 dB。
class _EqBand extends StatelessWidget {
  const _EqBand({
    required this.label,
    required this.gain,
    required this.onChanged,
  });

  final String label;
  final double gain;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final value = '${gain > 0 ? '+' : ''}${gain.toStringAsFixed(1)}';
    return Column(
      children: [
        Text(value, maxLines: 1, style: TextStyle(fontSize: 11, color: p.text)),
        const SizedBox(height: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              const thumb = 18.0;
              final travel = box.maxHeight - thumb;
              double yOf(double g) => (12 - g) / 24 * travel + thumb / 2;
              void update(double y) {
                final raw = 12 - (y - thumb / 2) / travel * 24;
                final next = (raw.clamp(-12.0, 12.0) * 2).round() / 2;
                if (next != gain) onChanged(next);
              }

              final top = yOf(gain > 0 ? gain : 0);
              final bottom = yOf(gain < 0 ? gain : 0);
              return Semantics(
                slider: true,
                label: '$label Hz',
                value: '$value dB',
                increasedValue: '${(gain + 0.5).clamp(-12, 12)} dB',
                decreasedValue: '${(gain - 0.5).clamp(-12, 12)} dB',
                onIncrease: () => onChanged((gain + 0.5).clamp(-12.0, 12.0)),
                onDecrease: () => onChanged((gain - 0.5).clamp(-12.0, 12.0)),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => update(d.localPosition.dy),
                  onDoubleTap: () => onChanged(0),
                  onVerticalDragUpdate: (d) => update(d.localPosition.dy),
                  child: Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      _bar(thumb / 2, travel, p.divider),
                      _bar(top, bottom - top, p.primary),
                      Positioned(
                        top: yOf(gain) - thumb / 2,
                        child: Container(
                          width: thumb,
                          height: thumb,
                          decoration: BoxDecoration(
                            color: p.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: p.surface, width: 3),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: TextStyle(fontSize: 11, color: p.textSecondary)),
      ],
    );
  }

  Widget _bar(double top, double height, Color color) => Positioned(
    top: top,
    child: Container(
      width: 4,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );
}
