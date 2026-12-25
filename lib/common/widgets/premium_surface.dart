import 'package:PiliPlus/common/motion/app_motion.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/premium_shadcn_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as material;
import 'package:shadcn_flutter/shadcn_flutter.dart' as shad;

/// A quiet shadcn surface for controls that need visual grouping.
///
/// Flat fills and zero elevation keep this inexpensive in scrolling lists.
class PremiumSurface extends StatefulWidget {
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
  State<PremiumSurface> createState() => _PremiumSurfaceState();
}

class _PremiumSurfaceState extends State<PremiumSurface> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) {
      setState(() => _pressed = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = material.Theme.of(context).colorScheme;

    return PremiumShadcnScope(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap == null ? null : (_) => _setPressed(true),
        onTapUp: widget.onTap == null ? null : (_) => _setPressed(false),
        onTapCancel: widget.onTap == null ? null : () => _setPressed(false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.985 : 1,
          duration: AppMotion.press,
          curve: AppMotion.exit,
          child: shad.Card(
            padding: widget.padding,
            filled: true,
            fillColor: widget.color ?? scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(widget.borderRadius),
            borderWidth: 0,
            clipBehavior: Clip.antiAlias,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
