import 'package:PiliPlus/common/style.dart';
import 'package:material_ui/material_ui.dart' as material;
import 'package:shadcn_flutter/shadcn_flutter.dart' as shad;

/// A quiet shadcn surface for controls that need visual grouping.
///
/// Keeps the surface flat (no blur or shadow) so it remains inexpensive in
/// scrolling lists and adapts its palette to the active Material brightness.
class PremiumSurface extends StatelessWidget {
  const PremiumSurface({
    required this.child,
    super.key,
    this.padding = const EdgeInsets.all(12),
    this.onTap,
    this.borderRadius = Style.cardRadius,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double borderRadius;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = material.Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(borderRadius);
    final shadTheme = scheme.brightness == Brightness.dark
        ? const shad.ThemeData.dark(
            colorScheme: shad.ColorSchemes.darkZinc,
            radius: 0.5,
          )
        : const shad.ThemeData(
            colorScheme: shad.ColorSchemes.lightZinc,
            radius: 0.5,
          );

    return shad.Theme(
      data: shadTheme,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: shad.Card(
          padding: padding,
          filled: true,
          fillColor: color ?? scheme.surfaceContainer,
          borderRadius: radius,
          borderWidth: 0,
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      ),
    );
  }
}
