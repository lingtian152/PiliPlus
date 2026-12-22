import 'package:material_ui/material_ui.dart';

/// Shared motion tokens for interactions across the whole app.
///
/// The values are intentionally short and use gentle ease-out curves so
/// feedback feels responsive without drawing attention to the animation.
abstract final class AppMotion {
  /// Small press feedback, such as button scaling.
  static const Duration press = Duration(milliseconds: 110);

  /// Short state changes and fades.
  static const Duration fast = Duration(milliseconds: 140);

  /// Standard in-page transitions.
  static const Duration standard = Duration(milliseconds: 220);

  /// Emphasized movements, such as navigation and bottom bars.
  static const Duration emphasized = Duration(milliseconds: 320);

  /// Image fade-in when a network image finishes loading.
  static const Duration imageFade = Duration(milliseconds: 140);

  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
}
