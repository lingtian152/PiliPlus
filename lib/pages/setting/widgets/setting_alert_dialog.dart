import 'package:flutter/material.dart';

Future<void> showSettingAlertDialog({
  required BuildContext context,
  required Widget title,
  required Widget content,
  required VoidCallback onConfirm,
  String confirmText = '确定',
}) async {
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
        title: title,
        content: content,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              '取消',
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
          ),
          TextButton(
            onPressed: onConfirm,
            child: Text(confirmText),
          ),
        ],
    ),
  );
}
