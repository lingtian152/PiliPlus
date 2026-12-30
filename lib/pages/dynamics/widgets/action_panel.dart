import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/dynamics_repost/view.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:material_ui/material_ui.dart';

class ActionPanel extends StatelessWidget {
  const ActionPanel({
    super.key,
    required this.item,
  });
  final DynamicItemModel item;

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    final primary = palette.primary;
    final outline = palette.textSecondary;
    final moduleStat = item.modules.moduleStat!;
    final forward = moduleStat.forward!;
    final comment = moduleStat.comment!;
    final like = moduleStat.like!;
    Widget actionButton({
      required String semanticLabel,
      required Widget icon,
      required Widget label,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: Semantics(
          button: true,
          label: semanticLabel,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppDesign.radiusSmall),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppDesign.space3),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  icon,
                  const SizedBox(width: AppDesign.space2),
                  Flexible(child: label),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        actionButton(
          semanticLabel: '转发',
          icon: Icon(FontAwesomeIcons.shareFromSquare, size: 16, color: outline),
          label: Text(
            forward.count != null
                ? NumUtils.numFormat(forward.count)
                : '转发',
            style: TextStyle(color: outline, fontSize: 12),
          ),
          onTap: () => showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (_) => RepostPanel(
              item: item,
              onSuccess: () {
                final count = forward.count ?? 0;
                forward.count = count + 1;
                if (context.mounted) {
                  (context as Element?)?.markNeedsBuild();
                }
              },
              replyInfo: item.basic?.replyInfo,
              mentionItem: item.modules.moduleAuthor?.mentionItem,
            ),
          ),
        ),
        actionButton(
          semanticLabel: '评论',
          icon: Icon(FontAwesomeIcons.comment, size: 16, color: outline),
          label: Text(
            comment.count != null
                ? NumUtils.numFormat(comment.count)
                : '评论',
            style: TextStyle(color: outline, fontSize: 12),
          ),
          onTap: () => PageUtils.pushDynDetail(
            item,
            isPush: true,
            viewComment: true,
          ),
        ),
        Builder(
          builder: (context) {
            final isLiked = like.status ?? false;
            final icon = isLiked
                ? FontAwesomeIcons.solidThumbsUp
                : FontAwesomeIcons.thumbsUp;
            final label = isLiked ? '已赞' : '点赞';
            final color = isLiked ? primary : outline;
            return actionButton(
              semanticLabel: label,
              icon: Icon(icon, size: 16, color: color),
              label: AnimatedSwitcher(
                duration: AppDesign.motionStandard,
                child: Text(
                  like.count != null
                      ? NumUtils.numFormat(like.count)
                      : '点赞',
                  key: ValueKey<int?>(like.count),
                  style: TextStyle(color: color, fontSize: 12),
                ),
              ),
              onTap: () => RequestUtils.onLikeDynamic(
                item,
                isLiked,
                () {
                  if (context.mounted) {
                    (context as Element?)?.markNeedsBuild();
                  }
                },
              ),
            );
          },
        ),
      ],
    );
  }
}
