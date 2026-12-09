import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/pages/setting/widgets/audio_effect_panel.dart';
import 'package:material_ui/material_ui.dart';

class AudioEffectPage extends StatelessWidget {
  const AudioEffectPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SimpleScaffold(
      appBar: AppBar(title: const Text('音频效果')),
      body: const ViewSafeArea(
        child: AudioEffectPanel(showDebug: true),
      ),
    );
  }
}
