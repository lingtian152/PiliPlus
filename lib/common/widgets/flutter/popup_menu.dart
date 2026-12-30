import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show PopupMenuEntry;

/// Custom menu entry that uses PiliPlus typography and spacing tokens.
class CustomPopupMenuItem<T> extends PopupMenuEntry<T> {
  const CustomPopupMenuItem({
    super.key,
    this.value,
    this.height = 48,
    required this.child,
  });

  final T? value;

  @override
  final double height;

  final Widget? child;

  @override
  bool represents(T? value) => value == this.value;

  @override
  CustomPopupMenuItemState<T> createState() => CustomPopupMenuItemState<T>();
}

class CustomPopupMenuItemState<T> extends State<CustomPopupMenuItem<T>> {
  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    return AnimatedDefaultTextStyle(
      style: TextStyle(
        color: palette.text,
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
      duration: AppDesign.motionFast,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: widget.height),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class CustomPopupMenuDivider extends PopupMenuEntry<Never> {
  const CustomPopupMenuDivider({
    super.key,
    required this.height,
    this.thickness,
    this.indent,
    this.endIndent,
    this.radius,
  });

  @override
  final double height;
  final double? thickness;
  final double? indent;
  final double? endIndent;
  final BorderRadiusGeometry? radius;

  @override
  bool represents(void value) => false;

  @override
  State<CustomPopupMenuDivider> createState() => _CustomPopupMenuDividerState();
}

class _CustomPopupMenuDividerState extends State<CustomPopupMenuDivider> {
  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    return SizedBox(
      height: widget.height,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: widget.indent ?? 0,
          end: widget.endIndent ?? 0,
        ),
        child: Align(
          alignment: Alignment.center,
          child: Container(
            height: widget.thickness ?? 1,
            decoration: BoxDecoration(
              color: palette.divider,
              borderRadius: widget.radius ?? BorderRadius.zero,
            ),
          ),
        ),
      ),
    );
  }
}
