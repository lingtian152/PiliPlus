import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/motion/app_motion.dart';
import 'package:PiliPlus/common/widgets/selection_text.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

class HttpError extends StatelessWidget {
  const HttpError({
    super.key,
    this.isSliver = true,
    this.errMsg,
    this.onReload,
    this.btnText,
    this.safeArea = true,
  });

  final bool isSliver;
  final String? errMsg;
  final VoidCallback? onReload;
  final String? btnText;
  final bool safeArea;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final child = Column(
      mainAxisSize: .min,
      mainAxisAlignment: .center,
      crossAxisAlignment: .center,
      children: [
        const SizedBox(height: 32),
        SvgPicture.asset(Assets.error, height: 140),
        const SizedBox(height: 24),
        Padding(
          padding: const .symmetric(horizontal: 24),
          child: SelectionText(
            errMsg ?? '没有数据',
            textAlign: .center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (onReload != null)
          Padding(
            padding: const .only(top: 16),
            child: FilledButton.tonalIcon(
              onPressed: onReload,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(btnText ?? '重新加载'),
            ),
          ),
        if (safeArea)
          SizedBox(height: 32 + MediaQuery.viewPaddingOf(context).bottom),
      ],
    );

    final animated = TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: AppMotion.standard,
      curve: AppMotion.enter,
      builder: (context, value, child) => Opacity(opacity: value, child: child),
      child: child,
    );

    return isSliver
        ? SliverToBoxAdapter(child: animated)
        : SizedBox(width: double.infinity, child: animated);
  }
}
