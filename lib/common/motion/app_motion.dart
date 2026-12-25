import 'package:material_ui/material_ui.dart';

/// Short, unobtrusive motion shared by ordinary app pages.
abstract final class AppMotion {
  static const Duration press = Duration(milliseconds: 100);
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration standard = Duration(milliseconds: 220);
  static const Duration emphasized = Duration(milliseconds: 300);
  static const Duration imageFade = Duration(milliseconds: 140);

  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
}
