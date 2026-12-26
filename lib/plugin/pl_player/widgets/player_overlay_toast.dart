import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/player_motion.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// Translucent pill used by the player's transient gesture feedback.
class PlayerToast extends StatelessWidget {
  const PlayerToast({
    super.key,
    required this.visible,
    required this.child,
    this.alignment = Alignment.center,
    this.translation,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    this.backgroundColor = const Color(0xB512151A),
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
  });

  final bool visible;
  final Widget child;
  final AlignmentGeometry alignment;
  final Offset? translation;
  final EdgeInsetsGeometry padding;
  final Color backgroundColor;
  final BorderRadiusGeometry borderRadius;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: true,
      child: Align(
        alignment: alignment,
        child: FractionalTranslation(
          translation: translation ?? Offset.zero,
          child: AnimatedOpacity(
            curve: PlayerMotion.enter,
            duration: PlayerMotion.feedback,
            opacity: visible ? 1.0 : 0.0,
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: borderRadius,
                border: const Border.fromBorderSide(
                  BorderSide(color: Color(0x24FFFFFF)),
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

const _toastTextStyle = TextStyle(color: Colors.white, fontSize: 13);
const _toastTimeStyle = TextStyle(color: Colors.white, fontSize: 12);

/// "倍速中" feedback shown while a long-press speed gesture is active.
class PlayerSpeedToast extends StatelessWidget {
  const PlayerSpeedToast({
    super.key,
    required this.controller,
    required this.isFullScreen,
  });

  final PlPlayerController controller;
  final bool isFullScreen;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final speed = controller.enableAutoLongPressSpeed
          ? (controller.longPressStatus.value
                    ? controller.lastPlaybackSpeed
                    : controller.playbackSpeed) *
                2
          : controller.longPressSpeed;
      return PlayerToast(
        visible: controller.longPressStatus.value,
        alignment: Alignment.topCenter,
        translation: isFullScreen
            ? const Offset(0.0, 1.2)
            : const Offset(0.0, 0.8),
        padding: const EdgeInsets.all(6),
        child: Text('$speed倍速中', style: _toastTextStyle),
      );
    });
  }
}

/// Current position feedback shown while the user scrubs the video.
class PlayerSeekTimeToast extends StatelessWidget {
  const PlayerSeekTimeToast({
    super.key,
    required this.controller,
    required this.isFullScreen,
  });

  final PlPlayerController controller;
  final bool isFullScreen;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final visible = controller.isSeeking.value && controller.hoverDx == null;
      return PlayerToast(
        visible: visible,
        alignment: Alignment.topCenter,
        translation: isFullScreen
            ? const Offset(0.0, 1.2)
            : const Offset(0.0, 0.8),
        child: Row(
          spacing: 2,
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Obx(
              () => Text(
                DurationUtils.formatDuration(controller.seekPosition.value),
                style: _toastTimeStyle,
              ),
            ),
            const Text('/', style: _toastTimeStyle),
            Obx(
              () => Text(
                DurationUtils.formatDuration(controller.duration.value),
                style: _toastTimeStyle,
              ),
            ),
          ],
        ),
      );
    });
  }
}

/// Volume feedback shown while the volume is being adjusted.
class PlayerVolumeToast extends StatelessWidget {
  const PlayerVolumeToast({super.key, required this.controller});

  final PlPlayerController controller;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final volume = controller.volume.value;
      return PlayerToast(
        visible: controller.volumeIndicator.value,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              volume == 0.0
                  ? Icons.volume_off
                  : volume < 0.5
                  ? Icons.volume_down
                  : Icons.volume_up,
              color: Colors.white,
              size: 20.0,
            ),
            const SizedBox(width: 2.0),
            Text(
              '${(volume * 100.0).round()}%',
              style: _toastTextStyle,
            ),
          ],
        ),
      );
    });
  }
}

/// Brightness feedback shown while the screen brightness is being adjusted.
class PlayerBrightnessToast extends StatelessWidget {
  const PlayerBrightnessToast({
    super.key,
    required this.visible,
    required this.value,
  });

  final RxBool visible;
  final RxDouble value;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final brightness = value.value;
      return PlayerToast(
        visible: visible.value,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              brightness < 1.0 / 3.0
                  ? Icons.brightness_low
                  : brightness < 2.0 / 3.0
                  ? Icons.brightness_medium
                  : Icons.brightness_high,
              color: Colors.white,
              size: 18.0,
            ),
            const SizedBox(width: 2.0),
            Text(
              '${(brightness * 100.0).round()}%',
              style: _toastTextStyle,
            ),
          ],
        ),
      );
    });
  }
}
