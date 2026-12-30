import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:flutter/widgets.dart';

/// A compact toggle whose appearance is independent of Material themes.
class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.thumbIcon,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;
  final Widget? thumbIcon;

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    final active = value && enabled;
    final trackColor = !enabled
        ? palette.border.withValues(alpha: 0.35)
        : active
            ? palette.primary
            : palette.surfaceSunken;
    final callback = enabled && onChanged != null ? () => onChanged!(!value) : null;
    return Semantics(
      toggled: value,
      enabled: callback != null,
      onTap: callback,
      child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: callback,
      child: SizedBox(
        width: 48,
        height: 32,
        child: Center(
          child: AnimatedContainer(
            duration: AppDesign.motionFast,
            curve: AppDesign.motionCurve,
            width: 42,
            height: 24,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: trackColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: active ? palette.primary : palette.border,
                width: 1,
              ),
            ),
            child: AnimatedAlign(
              duration: AppDesign.motionFast,
              curve: AppDesign.motionCurve,
              alignment: active ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: active ? palette.onPrimary : palette.textTertiary,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: thumbIcon == null
                    ? null
                    : IconTheme(
                        data: IconThemeData(
                          color: active ? palette.primary : palette.surface,
                          size: 10,
                        ),
                        child: thumbIcon!,
                      ),
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}
