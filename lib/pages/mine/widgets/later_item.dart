import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/press_scale.dart';
import 'package:PiliPlus/models_new/later/list.dart';
import 'package:PiliPlus/pages/later/widgets/video_card_h_later.dart'
    show onPushLater;
import 'package:material_ui/material_ui.dart';

class MineLaterItem extends StatelessWidget {
  const MineLaterItem({super.key, required this.item, required this.onPop});

  final LaterItemModel item;
  final VoidCallback onPop;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return PressScale(
      scale: 0.97,
      child: InkWell(
        onTap: () => onPushLater(item).whenComplete(onPop),
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Stack(
              clipBehavior: .none,
              children: [
                NetworkImgLayer(src: item.pic, width: 180, height: 110),
                ?item.label,
                ...item.progressIndicator(colorScheme),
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
