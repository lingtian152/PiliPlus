import 'package:PiliPlus/pages/common/multi_select/base.dart';
import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' show AppBar;
import 'package:flutter/material.dart' show Icon, Icons;

class MultiSelectAppBarWidget extends StatelessWidget
    implements PreferredSizeWidget {
  final MultiSelectBase ctr;
  final bool? visible;
  final AppBar child;
  final List<Widget>? actions;

  const MultiSelectAppBarWidget({
    super.key,
    required this.ctr,
    this.visible,
    this.actions,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (visible ?? ctr.enableMultiSelect.value) {
      final palette = AppTheme.of(context);
      return AppBar(
        bottom: child.bottom,
        leading: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: ctr.handleSelect,
          child: const Center(child: Icon(Icons.close_outlined, size: 22)),
        ),
        title: Obx(() => Text('已选: ${ctr.checkedCount}')),
        actions: [
          _AppBarAction(
            label: '全选',
            onTap: () => ctr.handleSelect(checked: true),
          ),
          ...?actions,
          _AppBarAction(
            label: '移除',
            color: palette.error,
            onTap: () {
              if (ctr.checkedCount == 0) return;
              ctr.onRemove();
            },
          ),
          const SizedBox(width: 6),
        ],
      );
    }
    return child;
  }

  @override
  Size get preferredSize => child.preferredSize;
}


class _AppBarAction extends StatelessWidget {
  const _AppBarAction({
    required this.label,
    required this.onTap,
    this.color,
  });

  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        child: Text(
          label,
          style: TextStyle(
            color: color ?? palette.primary,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
