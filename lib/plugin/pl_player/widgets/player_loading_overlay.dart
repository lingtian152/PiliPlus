import 'dart:math' as math;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// The player's loading layer.
///
/// Shows the legacy Bilibili loading animation while the first video payload
/// is being fetched, then falls back to a lightweight buffering indicator for
/// later data requests and playback stalls. The overlays are display-only and
/// never trigger a reload or consume player gestures.
class PlayerLoadingOverlay extends StatelessWidget {
  const PlayerLoadingOverlay({super.key, required this.controller});

  final PlPlayerController controller;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final dataStatus = controller.dataStatus.value;
      final isInitialLoading =
          dataStatus == DataStatus.loading &&
          !controller.hasCompletedInitialLoad;
      final isDataLoading = dataStatus == DataStatus.loading;
      final isPlaybackBuffering =
          controller.isBuffering.value && controller.playerStatus.isPlaying;

      if (isInitialLoading) {
        return PlayerInitialLoadingOverlay(controller: controller);
      }
      if (isDataLoading || isPlaybackBuffering) {
        return PlayerBufferingOverlay(controller: controller);
      }
      return const SizedBox.shrink();
    });
  }
}

/// Full-surface loading view shown before the player has produced its first
/// frame. The white backdrop mirrors the legacy Bilibili player.
class PlayerInitialLoadingOverlay extends StatelessWidget {
  const PlayerInitialLoadingOverlay({super.key, required this.controller});

  final PlPlayerController controller;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: AbsorbPointer(
        child: ColoredBox(
          color: Colors.white,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final tvWidth = math.min(constraints.maxWidth * 0.42, 226.0);
              return Stack(
                alignment: Alignment.center,
                children: [
                  Image.asset(
                    'assets/images/legacy_player_loading.gif',
                    width: tvWidth,
                    fit: BoxFit.contain,
                    semanticLabel: '哔哩哔哩旧版小电视加载动画',
                    gaplessPlayback: true,
                  ),
                  Positioned(
                    left: 16,
                    bottom: 12,
                    child: DefaultTextStyle(
                      style: const TextStyle(
                        color: Color(0xFF212121),
                        fontSize: 11,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('哔哩哔哩动画'),
                          Obx(() {
                            final buffered = controller.buffered.value;
                            return Text(
                              buffered > 0
                                  ? '正在缓冲 ${DurationUtils.formatDuration(buffered)}'
                                  : '正在加载视频...',
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Compact buffering indicator used after the first frame or during playback
/// stalls. It is centered and only intercepts taps inside the indicator itself,
/// so the surrounding controls remain usable.
class PlayerBufferingOverlay extends StatelessWidget {
  const PlayerBufferingOverlay({super.key, required this.controller});

  final PlPlayerController controller;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AbsorbPointer(
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [Colors.black26, Colors.transparent],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _BufferingIndicator(),
              const SizedBox(height: 4),
              Obx(() {
                final buffered = controller.buffered.value;
                final label = buffered > 0
                    ? DurationUtils.formatDuration(buffered)
                    : '加载中...';
                return AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: Text(
                    label,
                    key: ValueKey(label),
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }
}

class _BufferingIndicator extends StatefulWidget {
  const _BufferingIndicator();

  @override
  State<_BufferingIndicator> createState() => _BufferingIndicatorState();
}

class _BufferingIndicatorState extends State<_BufferingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animationController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final Animation<double> _opacity =
      Tween<double>(
        begin: 0.55,
        end: 1.0,
      ).animate(
        CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
      );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _animationController
        ..stop()
        ..value = 1.0;
    } else if (!_animationController.isAnimating) {
      _animationController.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: Image.asset(
        Assets.buffering,
        height: 25,
        cacheHeight: 25.cacheSize(context),
        semanticLabel: '加载中',
        color: Colors.white,
      ),
    );
  }
}
