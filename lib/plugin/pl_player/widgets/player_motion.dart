import 'package:PiliPlus/common/motion/app_motion.dart';
import 'package:material_ui/material_ui.dart';

/// Shared motion spec for the player's interactive surfaces.
///
/// Keeping durations and curves in one place makes the controls, toasts and
/// gesture feedback feel like a single, consistent response instead of a set
/// of unrelated animations.
abstract final class PlayerMotion {
  /// Press feedback for buttons.
  static const Duration press = AppMotion.press;

  /// Controls sliding in when the user reveals the overlay.
  static const Duration controlsIn = AppMotion.standard;

  /// Controls sliding out when the overlay hides again.
  static const Duration controlsOut = AppMotion.fast;

  /// Fade used by short-lived feedback overlays.
  static const Duration feedback = AppMotion.standard;

  static const Curve enter = AppMotion.enter;
  static const Curve exit = AppMotion.exit;
}
