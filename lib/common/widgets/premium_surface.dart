import 'package:PiliPlus/common/style.dart';
import 'package:material_ui/material_ui.dart';

/// A quiet, lightly rounded surface for controls that need visual grouping.
/// Avoids shadows and decorative borders to keep scrolling inexpensive.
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
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(borderRadius);

    return Material(
      color: color ?? scheme.surfaceContainer,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
