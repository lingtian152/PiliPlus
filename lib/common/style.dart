import 'package:material_ui/material_ui.dart'
    show BorderRadius, Radius, BoxConstraints, ButtonStyle, VisualDensity;

/// Shared geometry tokens for the Material 3 visual language.
///
/// Keep these values centralized so cards, dialogs, sheets and controls can
/// evolve together without changing page behaviour or business logic.
abstract final class Style {
  static const cardSpace = 12.0;
  static const safeSpace = 12.0;
  static const pageHorizontal = 16.0;
  static const pageHorizontalWide = 24.0;
  static const sectionGap = 24.0;
  static const sectionInset = 12.0;
  static const listItemVertical = 12.0;

  // Material 3 uses softer, more generous corner geometry.
  static const smallRadius = 10.0;
  static const controlRadius = 14.0;
  static const cardRadius = 20.0;
  static const mediaRadius = 16.0;
  static const dialogRadius = 28.0;
  static const sheetRadius = 28.0;

  static const appBarHeight = 60.0;
  static const compactAppBarHeight = 56.0;
  static const navigationBarHeight = 76.0;
  static const controlHeight = 44.0;
  static const appBarTitleFontSize = 18.0;
  static const dialogTitleFontSize = 20.0;
  static const tabHorizontalPadding = 12.0;

  static const controlBorderRadius = BorderRadius.all(
    Radius.circular(controlRadius),
  );
  static const cardBorderRadius = BorderRadius.all(
    Radius.circular(cardRadius),
  );
  static const mdRadius = BorderRadius.all(imgRadius);
  static const imgRadius = Radius.circular(14);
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
