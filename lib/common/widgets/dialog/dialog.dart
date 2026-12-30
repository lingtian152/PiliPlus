import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:PiliPlus/common/widgets/dialog/app_dialog.dart';
import 'package:get/get.dart';
import 'package:flutter/widgets.dart';

Future<bool> showConfirmDialog({
  required BuildContext context,
  required Widget title,
  Widget? content,
  // @Deprecated('use `bool result = await showConfirmDialog()` instead')
  VoidCallback? onConfirm,
}) async {
  return await showAppDialog<bool>(
        context: context,
        builder: (context) => AppDialog(
          title: title,
          content: content,
          actions: [
            AppDialogAction(
              label: '取消',
              onPressed: Get.back,
              color: AppTheme.of(context).textSecondary,
            ),
            AppDialogAction(
              label: '确认',
              isPrimary: true,
              onPressed: () {
                Get.back(result: true);
                onConfirm?.call();
              },
            ),
          ],
        ),
      ) ??
      false;
}

Widget _statusItem(BuildContext context, {
  required bool enabled,
  required String text,
  required VoidCallback onTap,
}) {
  final palette = AppTheme.of(context);
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: enabled ? onTap : null,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '标记为 $text',
              style: TextStyle(
                color: enabled ? palette.text : palette.textTertiary,
                fontSize: 14,
              ),
            ),
          ),
          if (!enabled) Text('✓', style: TextStyle(fontSize: 18, color: palette.primary)),
        ],
      ),
    ),
  );
}

void showPgcFollowDialog({
  required BuildContext context,
  required String type,
  required int followStatus,
  required ValueChanged<int> onUpdateStatus,
}) {
  showAppDialog<void>(
    context: context,
    builder: (context) => AppDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ...const [
            (followStatus: 3, title: '看过'),
            (followStatus: 2, title: '在看'),
            (followStatus: 1, title: '想看'),
          ].map(
            (item) => _statusItem(
              context,
              enabled: followStatus != item.followStatus,
              text: item.title,
              onTap: () {
                Get.back();
                onUpdateStatus(item.followStatus);
              },
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              Get.back();
              onUpdateStatus(-1);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('取消$type', style: TextStyle(color: AppTheme.of(context).text)),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
