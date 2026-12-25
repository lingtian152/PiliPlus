import 'package:material_ui/material_ui.dart'
    show BorderRadius, Radius, BoxConstraints, ButtonStyle, VisualDensity;

/// Shared geometry tokens for the Material 3 visual language.
///
/// Keep these values centralized so cards, dialogs, sheets and controls can
/// evolve together without changing page behaviour or business logic.
abstract final class Style {
  static const cardSpace = 14.0;
  static const safeSpace = 16.0;
  static const pageHorizontal = 16.0;
  static const pageHorizontalWide = 28.0;
  static const sectionGap = 28.0;
  static const sectionInset = 12.0;
  static const listItemVertical = 10.0;

  // Compact geometry keeps surfaces calm and avoids oversized pill shapes.
  static const smallRadius = 8.0;
  static const controlRadius = 10.0;
  static const cardRadius = 14.0;
  static const mediaRadius = 12.0;
  static const dialogRadius = 20.0;
  static const sheetRadius = 22.0;
  static const pillRadius = 999.0;

  static const hairlineAlpha = 0.24;
  static const cardBorderAlpha = 0.18;

  static const appBarHeight = 56.0;
  static const compactAppBarHeight = 56.0;
  static const navigationBarHeight = 68.0;
  static const controlHeight = 44.0;
  static const appBarTitleFontSize = 18.0;
  static const dialogTitleFontSize = 20.0;
  static const tabHorizontalPadding = 12.0;

  static const controlBorderRadius = BorderRadius.all(
    Radius.circular(controlRadius),
  );
  static const cardBorderRadius = BorderRadius.all(Radius.circular(cardRadius));
  static const pillBorderRadius = BorderRadius.all(Radius.circular(pillRadius));
  static const mdRadius = BorderRadius.all(imgRadius);
  static const imgRadius = Radius.circular(12);
  static const borderRadius6 = BorderRadius.all(.circular(8));
  static const aspectRatio = 16 / 10;
  static const aspectRatio16x9 = 16 / 9;
  static const aspectRatio3x4 = 3 / 4;
  static const imgMaxRatio = 2.6;
  static const bottomSheetRadius = BorderRadius.vertical(
    top: .circular(sheetRadius),
  );
  static const dialogFixedConstraints = BoxConstraints.tightFor(width: 420);
  static const topBarHeight = 56.0;
  static const buttonStyle = ButtonStyle(
    visualDensity: VisualDensity(horizontal: -1, vertical: -1),
    tapTargetSize: .shrinkWrap,
  );
  static const placeHolder = '\uFFFC';
}
