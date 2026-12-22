import 'package:PiliPlus/plugin/pl_player/widgets/player_motion.dart';
import 'package:material_ui/material_ui.dart';

/// Wraps a tappable player control with a restrained press scale.
///
/// The scale is kept subtle and short so the feedback is felt rather than
/// seen, and it never competes with the control's own content animation.
class PlayerPressable extends StatefulWidget {
  const PlayerPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.behavior = HitTestBehavior.opaque,
    this.pressedScale = 0.94,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final HitTestBehavior behavior;
  final double pressedScale;

  @override
  State<PlayerPressable> createState() => _PlayerPressableState();
}

class _PlayerPressableState extends State<PlayerPressable> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final hasPrimaryAction = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: hasPrimaryAction ? (_) => _setPressed(true) : null,
      onTapUp: hasPrimaryAction ? (_) => _setPressed(false) : null,
      onTapCancel: hasPrimaryAction ? () => _setPressed(false) : null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _setPressed(false);
              widget.onLongPress!();
            },
      onLongPressEnd: (_) => _setPressed(false),
      onLongPressCancel: () => _setPressed(false),
      onSecondaryTapDown: widget.onSecondaryTap == null
          ? null
          : (_) => _setPressed(true),
      onSecondaryTapUp: widget.onSecondaryTap == null
          ? null
          : (_) => _setPressed(false),
      onSecondaryTapCancel: widget.onSecondaryTap == null
          ? null
          : () => _setPressed(false),
      onSecondaryTap: widget.onSecondaryTap,
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: PlayerMotion.press,
        curve: PlayerMotion.enter,
        child: widget.child,
      ),
    );
  }
}
