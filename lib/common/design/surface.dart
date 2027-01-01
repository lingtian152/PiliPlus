import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:flutter/widgets.dart';

import 'tokens.dart';

/// 内容卡片：信息区、列表项、合集栏。
class UiCard extends StatelessWidget {
  const UiCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(UiSpace.m),
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(UiRadius.card),
          border: Border.all(color: p.divider),
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
