import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/press_scale.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/history/widgets/item.dart' show onPushHistory;
import 'package:material_ui/material_ui.dart';

class MineHistoryItem extends StatelessWidget {
  const MineHistoryItem({super.key, required this.item, required this.onPop});

  final HistoryItemModel item;
  final VoidCallback onPop;

  @override
  Widget build(BuildContext context) {
    final hasDuration = item.hasDuration;
    final colorScheme = ColorScheme.of(context);
    return PressScale(
      scale: 0.97,
      child: InkWell(
        onTap: () => onPushHistory(item).whenComplete(onPop),
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Stack(
            clipBehavior: .none,
            children: [
              NetworkImgLayer(src: item.cover, width: 180, height: 110),
              if (hasDuration) ...item.progressIndicator(colorScheme),
              ?item.label,
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              item.title ?? '',
              maxLines: 2,
              overflow: .ellipsis,
              style: TextStyle(
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
