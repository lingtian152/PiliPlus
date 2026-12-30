import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:flutter/widgets.dart';

class NormalItem extends StatefulWidget {
  final String? title;
  final ValueGetter<String>? getTitle;
  final String? subtitle;
  final ValueGetter<String>? getSubtitle;
  final Widget? leading;
  final Widget Function(AppPalette palette)? getTrailing;
  final void Function(BuildContext context, VoidCallback setState)? onTap;
  final EdgeInsetsGeometry? contentPadding;
  final TextStyle? titleStyle;

  const NormalItem({
    this.title,
    this.getTitle,
    this.subtitle,
    this.getSubtitle,
    this.leading,
    this.getTrailing,
    this.onTap,
    this.contentPadding,
    this.titleStyle,
    super.key,
  }) : assert(title != null || getTitle != null);

  @override
  State<NormalItem> createState() => _NormalItemState();
}

class _NormalItemState extends State<NormalItem> {
  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    Widget? subtitle;
    if ((widget.subtitle ?? widget.getSubtitle?.call()) case final text?) {
      subtitle = Text(
        text,
        style: TextStyle(color: palette.textSecondary, fontSize: 12),
      );
    }
    return Semantics(
      button: widget.onTap != null,
      enabled: widget.onTap != null,
      onTap: widget.onTap == null ? null : () => widget.onTap!(context, refresh),
      child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap == null ? null : () => widget.onTap!(context, refresh),
      child: Padding(
        padding: widget.contentPadding ??
            const EdgeInsets.symmetric(horizontal: AppDesign.settingsRowHorizontalPadding, vertical: AppDesign.settingsRowVerticalPadding),
        child: Row(
          children: [
            if (widget.leading != null) ...[
              IconTheme(
                data: IconThemeData(color: palette.textSecondary, size: 22),
                child: widget.leading!,
              ),
              const SizedBox(width: 16),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.title ?? widget.getTitle!(),
                    style: widget.titleStyle ??
                        TextStyle(
                          color: palette.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    subtitle,
                  ],
                ],
              ),
            ),
            if (widget.getTrailing != null) ...[
              const SizedBox(width: 12),
              widget.getTrailing!(palette),
            ],
          ],
        ),
      ),
      ),
    );
  }

  void refresh() {
    if (mounted) {
      setState(() {});
    }
  }
}
