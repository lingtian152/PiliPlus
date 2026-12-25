import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/premium_shadcn_scope.dart';
import 'package:material_ui/material_ui.dart' as material;
import 'package:shadcn_flutter/shadcn_flutter.dart' as shad;

/// A quiet shadcn surface for controls that need visual grouping.
///
/// Flat fills and zero elevation keep this inexpensive in scrolling lists.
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

    return PremiumShadcnScope(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: shad.Card(
          padding: padding,
          filled: true,
          fillColor: color ?? scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(borderRadius),
          borderWidth: 0,
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      ),
    );
  }
}
