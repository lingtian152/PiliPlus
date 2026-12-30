import 'package:PiliPlus/common/theme/app_theme.dart' show AppDesign;
import 'package:flutter/widgets.dart' show BorderRadius, Radius, BoxConstraints;
import 'package:material_ui/material_ui.dart' show ButtonStyle, VisualDensity, MaterialTapTargetSize;

/// Backwards-compatible names for legacy call sites.
///
/// New UI code should use [AppDesign] directly. Keeping these aliases prevents
/// older screens from drifting away from the shared design system while they
/// are migrated incrementally.
abstract final class Style {
  static const cardSpace = AppDesign.cardGap;
  static const safeSpace = AppDesign.pageGutter;

  static const radiusSmall = Radius.circular(AppDesign.radiusSmall);
  static const radiusMedium = Radius.circular(AppDesign.radiusMedium);
  static const radiusLarge = Radius.circular(AppDesign.radiusLarge);

  static const mdRadius = BorderRadius.all(imgRadius);
  static const imgRadius = radiusMedium;
  static const borderRadius6 = BorderRadius.all(radiusSmall);
  static const aspectRatio = AppDesign.imageAspectRatio;
  static const aspectRatio16x9 = AppDesign.videoAspectRatio;
  static const aspectRatio3x4 = AppDesign.portraitAspectRatio;
  static const imgMaxRatio = AppDesign.imageMaxAspectRatio;
  static const bottomSheetRadius = BorderRadius.vertical(top: radiusLarge);
  static const dialogFixedConstraints = BoxConstraints.tightFor(
    width: AppDesign.dialogWidth,
  );
  static const buttonStyle = ButtonStyle(
    visualDensity: VisualDensity(horizontal: -2, vertical: -1.25),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
  static const topBarHeight = AppDesign.topBarHeight;
  static const placeHolder = '\\uFFFC';
}
