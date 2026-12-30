import 'package:material_ui/material_ui.dart' show ColorScheme;
import 'package:flutter/widgets.dart';

/// Semantic design tokens owned by PiliPlus.
///
/// Material's ColorScheme is accepted only as an input adapter so existing
/// theme colors and Android dynamic colors remain compatible during migration.
@immutable
class AppPalette {
  const AppPalette({
    required this.primary,
    required this.onPrimary,
    required this.primarySoft,
    required this.onPrimarySoft,
    required this.secondary,
    required this.onSecondary,
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceSunken,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.border,
    required this.divider,
    required this.error,
    required this.onError,
    required this.success,
    required this.warning,
    required this.isDark,
  });

  /// 分层映射：颜色全部取自当前配色（动态取色或自选色），只调整层级。
  static ColorScheme tune(ColorScheme s) {
    final dark = s.brightness == Brightness.dark;
    return s.copyWith(
      surface: dark ? s.surface : s.surfaceContainerLow,
      surfaceContainerLowest: dark
          ? s.surfaceContainer
          : s.surfaceContainerLowest,
      surfaceContainerLow: dark ? s.surfaceContainerLow : s.surfaceContainer,
      surfaceContainerHigh: dark
          ? s.surfaceContainerHigh
          : s.surfaceContainerLowest,
    );
  }

  factory AppPalette.fromColorScheme(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    return AppPalette(
      primary: scheme.primary,
      onPrimary: scheme.onPrimary,
      primarySoft: scheme.primaryContainer,
      onPrimarySoft: scheme.onPrimaryContainer,
      secondary: scheme.secondary,
      onSecondary: scheme.onSecondary,
      background: scheme.surface,
      surface: scheme.surfaceContainerLowest,
      surfaceRaised: scheme.surfaceContainerHigh,
      surfaceSunken: scheme.surfaceContainerLow,
      text: scheme.onSurface,
      textSecondary: scheme.onSurfaceVariant,
      textTertiary: scheme.onSurfaceVariant.withValues(alpha: 0.68),
      border: scheme.outline,
      divider: scheme.outlineVariant.withValues(alpha: 0.6),
      error: scheme.error,
      onError: scheme.onError,
      success: const Color(0xFF26865B),
      warning: const Color(0xFFB7791F),
      isDark: isDark,
    );
  }

  final Color primary;
  final Color onPrimary;
  final Color primarySoft;
  final Color onPrimarySoft;
  final Color secondary;
  final Color onSecondary;
  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color surfaceSunken;
  final Color text;
  final Color textSecondary;
  final Color textTertiary;
  final Color border;
  final Color divider;
  final Color error;
  final Color onError;
  final Color success;
  final Color warning;
  final bool isDark;
}

/// Shared spacing, shape and motion values for the custom PiliPlus UI.
abstract final class AppDesign {
  static const double space1 = 2;
  static const double space2 = 4;
  static const double space3 = 8;
  static const double space4 = 12;
  static const double space5 = 16;
  static const double space6 = 20;
  static const double space8 = 28;
  static const double radiusSmall = 8;
  static const double radiusMedium = 12;
  static const double radiusLarge = 18;
  static const double navigationItemHeight = 46;
  static const double navigationRailWidth = 184;
  static const double navigationRailCompactWidth = 76;
  static const double searchFieldHeight = 44;
  static const double settingsRowHorizontalPadding = 16;
  static const double settingsRowVerticalPadding = 12;
  static const double dialogMaxWidth = 440;
  static const double dialogWidth = 420;
  static const double topBarHeight = 52;
  static const double cardGap = space4;

  /// 卡片用的贴地阴影，浮层请另加更大的阴影。
  static const List<BoxShadow> cardShadow = [
    BoxShadow(color: Color(0x0F0B1020), blurRadius: 12, offset: Offset(0, 4)),
  ];
  static const double pageGutter = space5;
  static const double imageAspectRatio = 16 / 10;
  static const double videoAspectRatio = 16 / 9;
  static const double portraitAspectRatio = 3 / 4;
  static const double imageMaxAspectRatio = 2.6;
  static const double dialogMaxHeightFactor = 0.82;

  static const double textCaption = 11;
  static const double textSmall = 12;
  static const double textBody = 14;
  static const double textBodyEmphasis = 15;
  static const double textTitle = 18;
  static const double textHeadline = 22;
  static const Duration motionFast = Duration(milliseconds: 140);
  static const Duration motionStandard = Duration(milliseconds: 220);
  static const Curve motionCurve = Curves.easeOutCubic;
}

/// Inherited access to PiliPlus semantic colors, independent of widget styling.
class AppTheme extends InheritedWidget {
  const AppTheme({
    required this.palette,
    required super.child,
    super.key,
  });

  final AppPalette palette;

  static AppPalette of(BuildContext context) {
    final inherited = context.dependOnInheritedWidgetOfExactType<AppTheme>();
    assert(inherited != null, 'AppTheme is missing above this context.');
    return inherited!.palette;
  }

  @override
  bool updateShouldNotify(AppTheme oldWidget) =>
      palette != oldWidget.palette;
}
