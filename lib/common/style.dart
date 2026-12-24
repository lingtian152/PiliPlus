import 'package:material_ui/material_ui.dart'
    show BorderRadius, Radius, BoxConstraints, ButtonStyle, VisualDensity;

abstract final class Style {
  static const cardSpace = 8.0;
  static const safeSpace = 12.0;
  static const pageHorizontal = 16.0;
  static const sectionGap = 20.0;
  static const smallRadius = 8.0;
  static const controlRadius = 12.0;
  static const cardRadius = 14.0;
  static const dialogRadius = 22.0;
  static const sheetRadius = 24.0;
  static const appBarHeight = 56.0;
  static const navigationBarHeight = 68.0;
  static const controlHeight = 40.0;
  static const appBarTitleFontSize = 17.0;
  static const dialogTitleFontSize = 18.0;
  static const tabHorizontalPadding = 10.0;
  static const controlBorderRadius = BorderRadius.all(
    Radius.circular(controlRadius),
  );
  static const cardBorderRadius = BorderRadius.all(
    Radius.circular(cardRadius),
  );
  static const mdRadius = BorderRadius.all(imgRadius);
  static const imgRadius = Radius.circular(12);
  static const borderRadius6 = BorderRadius.all(.circular(6));
  static const aspectRatio = 16 / 10;
  static const aspectRatio16x9 = 16 / 9;
  static const aspectRatio3x4 = 3 / 4;
  static const imgMaxRatio = 2.6;
  static const bottomSheetRadius = BorderRadius.vertical(
    top: .circular(sheetRadius),
  );
  static const dialogFixedConstraints = BoxConstraints.tightFor(width: 420);
  static const topBarHeight = 52.0;
  static const buttonStyle = ButtonStyle(
    visualDensity: VisualDensity(horizontal: -2, vertical: -1.25),
    tapTargetSize: .shrinkWrap,
  );
  static const placeHolder = '\uFFFC';
}
