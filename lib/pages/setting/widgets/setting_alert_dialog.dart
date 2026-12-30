import 'package:PiliPlus/common/widgets/dialog/app_dialog.dart';
import 'package:flutter/widgets.dart';

Future<void> showSettingAlertDialog({
  required BuildContext context,
  required Widget title,
  required Widget content,
  required VoidCallback onConfirm,
  String confirmText = '确定',
}) async {
  await showAppDialog<void>(
    context: context,
    builder: (context) => AppDialog(
      title: title,
      content: content,
      actions: [
        AppDialogAction(
          label: '取消',
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
        ),
        AppDialogAction(
          label: confirmText,
          isPrimary: true,
          onPressed: onConfirm,
        ),
      ],
    ),
  );
}
