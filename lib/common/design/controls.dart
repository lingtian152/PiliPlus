import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:flutter/widgets.dart';

import 'tokens.dart';

/// 居中胶囊标签。
class UiPillTabs extends StatelessWidget {
  const UiPillTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: UiSpace.xs,
          children: [
            for (final (i, label) in labels.indexed)
              GestureDetector(
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: uiMotion,
                  height: UiSize.tab,
                  padding: const EdgeInsets.symmetric(horizontal: UiSpace.l),
                  decoration: BoxDecoration(
                    color: i == index ? p.primary : null,
                    borderRadius: BorderRadius.circular(UiRadius.chip),
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: UiText.body,
                        fontWeight: FontWeight.w600,
                        color: i == index ? p.onPrimary : p.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 图标在上、文字或数量在下：点赞、投币、下载、稍后看等。
class UiAction extends StatelessWidget {
  const UiAction({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
    this.label = '',
    this.selected = false,
  });
  final IconData icon;
  final String semanticLabel, label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: '$semanticLabel $label',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 52,
          height: 52,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: UiSize.icon,
                color: selected ? p.primary : p.text,
              ),
              Text(
                label,
                maxLines: 1,
                style: TextStyle(fontSize: UiText.meta, color: p.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 弹幕输入框，发送按钮内嵌靠右。点击任一处打开应用现有的发送面板。
class UiDanmakuField extends StatelessWidget {
  const UiDanmakuField({super.key, required this.onTap, this.hint = '发个弹幕'});
  final VoidCallback onTap;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: UiSize.tab,
        padding: const EdgeInsets.fromLTRB(
          UiSpace.m,
          UiSpace.xs,
          UiSpace.xs,
          UiSpace.xs,
        ),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(UiSize.tab / 2),
          border: Border.all(color: p.divider),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                hint,
                maxLines: 1,
                style: TextStyle(fontSize: UiText.meta, color: p.textSecondary),
              ),
            ),
            Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: UiSpace.m),
              decoration: BoxDecoration(
                color: p.primary,
                borderRadius: BorderRadius.circular(UiSize.tab / 2),
              ),
              child: Text(
                '发送',
                style: TextStyle(
                  fontSize: UiText.meta,
                  fontWeight: FontWeight.w600,
                  color: p.onPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
