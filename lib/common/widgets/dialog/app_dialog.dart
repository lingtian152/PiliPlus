import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:flutter/widgets.dart';

/// A lightweight dialog surface styled by PiliPlus design tokens.
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    this.title,
    this.content,
    this.actions = const [],
    this.width,
  });

  final Widget? title;
  final Widget? content;
  final List<Widget> actions;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: width ?? AppDesign.dialogMaxWidth,
          maxHeight: MediaQuery.sizeOf(context).height * AppDesign.dialogMaxHeightFactor,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          decoration: BoxDecoration(
            color: palette.surfaceRaised,
            borderRadius: BorderRadius.circular(AppDesign.radiusLarge),
            border: Border.all(color: palette.border.withValues(alpha: 0.18)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 20, 22, 12),
                  child: DefaultTextStyle(
                    style: TextStyle(
                      color: palette.text,
                      fontSize: AppDesign.textTitle,
                      fontWeight: FontWeight.w600,
                    ),
                    child: title!,
                  ),
                ),
              if (content != null)
                Flexible(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      22,
                      title == null ? 20 : 0,
                      22,
                      12,
                    ),
                    child: DefaultTextStyle(
                      style: TextStyle(color: palette.text, fontSize: AppDesign.textBody),
                      child: content!,
                    ),
                  ),
                ),
              if (actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: actions,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class AppDialogAction extends StatelessWidget {
  const AppDialogAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.isPrimary = false,
    this.color,
  });

  final String label;
  final VoidCallback onPressed;
  final bool isPrimary;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    final foreground = color ?? (isPrimary ? palette.primary : palette.textSecondary);
    return Semantics(
      button: true,
      enabled: true,
      label: label,
      onTap: onPressed,
      child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Text(
          label,
          style: TextStyle(
            color: foreground,
            fontSize: AppDesign.textBody,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      ),
    );
  }
}

Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  return Navigator.of(context, rootNavigator: true).push<T>(
    RawDialogRoute<T>(
      pageBuilder: (context, animation, secondaryAnimation) => builder(context),
      barrierDismissible: barrierDismissible,
      barrierColor: const Color(0x66000000),
      transitionDuration: AppDesign.motionStandard,
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: AppDesign.motionCurve,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.98, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}
