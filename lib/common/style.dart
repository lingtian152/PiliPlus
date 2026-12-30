import 'package:flutter/widgets.dart' show BorderRadius, Radius, BoxConstraints;
import 'package:material_ui/material_ui.dart' show ButtonStyle, VisualDensity, MaterialTapTargetSize;

abstract final class Style {
  /// Base gap between related controls and card content.
  static const cardSpace = 12.0;

  /// Comfortable page gutter used by lists and horizontal cards.
  static const safeSpace = 16.0;

  static const radiusSmall = Radius.circular(10);
  static const radiusMedium = Radius.circular(16);
  static const radiusLarge = Radius.circular(24);

  static const mdRadius = BorderRadius.all(imgRadius);
  static const imgRadius = radiusMedium;
  static const borderRadius6 = BorderRadius.all(radiusSmall);
  static const aspectRatio = 16 / 10;
  static const aspectRatio16x9 = 16 / 9;
  static const aspectRatio3x4 = 3 / 4;
  static const imgMaxRatio = 2.6;
  static const bottomSheetRadius = BorderRadius.vertical(top: radiusLarge);
  static const dialogFixedConstraints = BoxConstraints.tightFor(width: 420);
  static const buttonStyle = ButtonStyle(
    visualDensity: VisualDensity(horizontal: -2, vertical: -1.25),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
  static const topBarHeight = 52.0;
  static const placeHolder = '\uFFFC';
}
