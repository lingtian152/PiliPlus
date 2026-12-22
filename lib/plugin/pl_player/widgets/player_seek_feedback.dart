import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/backward_seek.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/forward_seek.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/player_motion.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// Double-tap seek feedback shown on the left and right halves of the player.
///
/// The slots stay mounted so the outgoing indicator can fade out instead of
/// disappearing in a single frame, which keeps repeated double taps smooth.
class PlayerSeekFeedback extends StatelessWidget {
  const PlayerSeekFeedback({super.key, required this.controller});

  final PlPlayerController controller;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Row(
        children: [
          Expanded(
            child: Obx(
              () => _SeekFeedbackSlot(
                visible: controller.mountSeekBackwardButton.value,
                child: BackwardSeekIndicator(
                  duration: controller.fastForBackwardDuration,
                  onSubmitted: (duration) {
                    controller
                      ..mountSeekBackwardButton.value = false
                      ..onBackward(duration);
                  },
                ),
              ),
            ),
          ),
          const Spacer(flex: 2),
          Expanded(
            child: Obx(
              () => _SeekFeedbackSlot(
                visible: controller.mountSeekForwardButton.value,
                child: ForwardSeekIndicator(
                  duration: controller.fastForBackwardDuration,
                  onSubmitted: (duration) {
                    controller
                      ..mountSeekForwardButton.value = false
                      ..onForward(duration);
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SeekFeedbackSlot extends StatelessWidget {
  const _SeekFeedbackSlot({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: PlayerMotion.feedback,
      switchInCurve: PlayerMotion.enter,
      switchOutCurve: PlayerMotion.exit,
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: visible ? child : const SizedBox.shrink(),
    );
  }
}
