import 'dart:async' show StreamSubscription;

import 'package:PiliPlus/common/motion/app_motion.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:get/get_rx/src/rx_types/rx_types.dart' show RxBool;
import 'package:material_ui/material_ui.dart';

// ignore: camel_case_types
class RefreshIndicator_ extends StatefulWidget {
  const RefreshIndicator_({
    super.key,
    required this.isRefreshing,
  });

  final RxBool isRefreshing;

  @override
  State<RefreshIndicator_> createState() => _RefreshIndicatorState();
}

class _RefreshIndicatorState extends State<RefreshIndicator_>
    with TickerProviderStateMixin {
  late Color _color;
  late final StreamSubscription _listener;
  late final AnimationController _scaleController;
  late final CurvedAnimation _scaleAnimation;

  void _onRefreshChanged(bool isRefreshing) {
    if (!mounted) return;
    if (isRefreshing) {
      _scaleController.forward(from: 0);
      setState(() {});
    } else {
      _scaleController.reverse().whenComplete(_stopProgress);
    }
  }

  void _stopProgress() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _scaleController = AnimationController(
      vsync: this,
      duration: AppMotion.standard,
      reverseDuration: AppMotion.fast,
    );
    _scaleAnimation = CurvedAnimation(
      parent: _scaleController,
      curve: AppMotion.enter,
      reverseCurve: AppMotion.exit,
    );
    _listener = widget.isRefreshing.listen(_onRefreshChanged);
  }

  @override
  void dispose() {
    _listener.cancel();
    _scaleAnimation.dispose();
    _scaleController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colorScheme = ColorScheme.of(context);
    _color = colorScheme.isDark
        ? colorScheme.onInverseSurface
        : colorScheme.surface;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isRefreshing.value && _scaleController.isDismissed) {
      return const SizedBox.shrink();
    }
    return ScaleTransition(
      scale: _scaleAnimation,
      child: Center(
        child: SizedBox.square(
          dimension: 40,
          child: Material(
            type: .circle,
            elevation: 2.0,
            color: _color,
            child: const Padding(
              padding: .all(6),
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ),
        ),
      ),
    );
  }
}
