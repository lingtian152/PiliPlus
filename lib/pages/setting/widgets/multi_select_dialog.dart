import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:PiliPlus/common/widgets/dialog/app_dialog.dart';
import 'package:get/get.dart';
import 'package:flutter/widgets.dart';

class MultiSelectDialog<T> extends StatefulWidget {
  final Iterable<T> initValues;
  final String title;
  final Map<T, String> values;

  const MultiSelectDialog({
    super.key,
    required this.initValues,
    required this.values,
    required this.title,
  });

  @override
  State<MultiSelectDialog<T>> createState() => _MultiSelectDialogState<T>();
}

class _MultiSelectDialogState<T> extends State<MultiSelectDialog<T>> {
  late Set<T> _tempValues;

  @override
  void initState() {
    super.initState();
    _tempValues = widget.initValues.toSet();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    return AppDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: widget.values.entries.map((entry) {
            final checked = _tempValues.contains(entry.key);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() {
                if (checked) {
                  _tempValues.remove(entry.key);
                } else {
                  _tempValues.add(entry.key);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: checked ? palette.primary : null,
                        border: Border.all(
                          color: checked ? palette.primary : palette.border,
                          width: 1.5,
                        ),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      alignment: Alignment.center,
                      child: checked
                          ? const Text('✓', style: TextStyle(fontSize: 13, color: Color(0xFFFFFFFF), height: 1))
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        entry.value,
                        style: TextStyle(color: palette.text, fontSize: 14),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ),
      actions: [
        AppDialogAction(label: '取消', onPressed: Get.back),
        AppDialogAction(
          label: '确定',
          isPrimary: true,
          onPressed: () => Get.back(result: _tempValues),
        ),
      ],
    );
  }
}
