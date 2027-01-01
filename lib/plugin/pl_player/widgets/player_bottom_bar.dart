import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/disabled_icon.dart';
import 'package:PiliPlus/common/widgets/player_bar.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_control_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/common_btn.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/play_pause_btn.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/video_time.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:collection/collection.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

const _menuTextStyle = TextStyle(color: Colors.white, fontSize: 13);
const _menuDisabledTextStyle = TextStyle(
  color: Color(0x62FFFFFF),
  fontSize: 13,
);

/// Builds the row of controls displayed above the player progress bar.
///
/// Visibility of each control is derived from the player settings and the
/// current video type, so the player view only mounts a single widget and
/// does not need to know how individual controls are implemented.
class PlayerBottomBar extends StatelessWidget {
  const PlayerBottomBar({
    super.key,
    required this.controller,
    required this.videoDetailController,
    required this.introController,
    required this.isFullScreen,
    required this.isLandscape,
    required this.maxWidth,
    this.showEpisodes,
    this.showViewPoints,
  });

  final PlPlayerController controller;
  final VideoDetailController videoDetailController;
  final CommonIntroController introController;
  final bool isFullScreen;
  final bool isLandscape;
  final double maxWidth;
  final ugc.ShowEpisodes? showEpisodes;
  final VoidCallback? showViewPoints;

  double get _buttonWidth => isLandscape && isFullScreen ? 42 : 35;

  /// Part/season/episode controls are needed when the current video belongs
  /// to a collection rather than a standalone file.
  bool get _isSeason => introController.videoDetail.value.ugcSeason != null;
  bool get _isPart => introController.videoDetail.value.hasParts;
  bool get _isPgc => !videoDetailController.isUgc;
  bool get _isPlayAll => videoDetailController.isPlayAll;
  bool get _hasEpisodes => _isSeason || _isPart || _isPgc || _isPlayAll;

  @override
  Widget build(BuildContext context) {
    final isNotFileSource = !controller.isFileSource;
    final showWideControls =
        isFullScreen || controller.isDesktopPip || maxWidth >= 500;

    final left = <BottomControlType>[
      .playOrPause,
      .time,
      if (!isNotFileSource || _hasEpisodes) ...[.pre, .next],
    ];
    final right = <BottomControlType>[
      if (isNotFileSource && controller.showDmChart) .dmChart,
      if (controller.isAnim) .superResolution,
      if (controller.showViewPoints) .viewPoints,
      if (isNotFileSource && _hasEpisodes) .episode,
      if (showWideControls) .fit,
      if (isNotFileSource) .aiTranslate,
      .subtitle,
      .speed,
      if (isNotFileSource && showWideControls) .qa,
      if (!controller.isDesktopPip) .fullscreen,
    ];

    Widget buildControl(BottomControlType type) => switch (type) {
      .playOrPause => PlayOrPauseButton(plPlayerController: controller),
      .pre => _buildPrevious(),
      .next => _buildNext(),
      .time => _buildTime(),
      .dmChart => _buildDmChart(),
      .superResolution => _buildSuperResolution(),
      .viewPoints => _buildViewPoints(context),
      .episode => _buildEpisode(),
      .fit => _buildFit(),
      .aiTranslate => _buildAiTranslate(),
      .subtitle => _buildSubtitle(),
      .speed => _buildSpeed(),
      .qa => _buildQuality(),
      .fullscreen => _buildFullscreen(),
    };

    return PlayerBar(
      // 宽屏时在控制条中间放弹幕输入框
      title: isNotFileSource && maxWidth >= 700
          ? _DanmakuField(onTap: videoDetailController.showShootDanmakuSheet)
          : null,
      left: Row(
        mainAxisSize: .min,
        children: left.map(buildControl).toList(),
      ),
      right: Row(
        mainAxisSize: .min,
        children: right.map(buildControl).toList(),
      ),
    );
  }

  Widget _iconButton({
    required String tooltip,
    required Widget icon,
    VoidCallback? onTap,
    VoidCallback? onLongPress,
    VoidCallback? onSecondaryTap,
  }) => ComBtn(
    width: _buttonWidth,
    height: 30,
    tooltip: tooltip,
    icon: icon,
    onTap: onTap,
    onLongPress: onLongPress,
    onSecondaryTap: onSecondaryTap,
  );

  Widget _menuLabel(String label) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Text(label, style: _menuTextStyle),
  );

  PopupMenuButton<T> _menu<T>({
    required String tooltip,
    required T? initialValue,
    required PopupMenuItemBuilder<T> itemBuilder,
    required Widget child,
    ValueChanged<T>? onSelected,
  }) => PopupMenuButton<T>(
    tooltip: tooltip,
    requestFocus: false,
    initialValue: initialValue,
    color: Colors.black.withValues(alpha: 0.8),
    itemBuilder: itemBuilder,
    onSelected: onSelected,
    child: child,
  );

  Widget _buildPrevious() => _iconButton(
    tooltip: '上一集',
    icon: const Icon(Icons.skip_previous, size: 22, color: Colors.white),
    onTap: () {
      if (!introController.prevPlay()) {
        SmartDialog.showToast('已经是第一集了');
      }
    },
  );

  Widget _buildNext() => _iconButton(
    tooltip: '下一集',
    icon: const Icon(Icons.skip_next, size: 22, color: Colors.white),
    onTap: () {
      if (!introController.nextPlay()) {
        SmartDialog.showToast('已经是最后一集了');
      }
    },
  );

  Widget _buildTime() => Obx(
    () => VideoTimeLabel(
      position: DurationUtils.formatDuration(controller.position.value),
      duration: DurationUtils.formatDuration(controller.duration.value),
    ),
  );

  Widget _buildDmChart() => Obx(() {
    final list = videoDetailController.dmTrend.value?.dataOrNull;
    if (list == null || list.isEmpty) return const SizedBox.shrink();
    final show = videoDetailController.showDmTrendChart.value;
    return _iconButton(
      tooltip: '高能进度条',
      icon: DisabledIcon(
        disable: !show,
        child: const Icon(Icons.show_chart, size: 22, color: Colors.white),
      ),
      onTap: () => videoDetailController.showDmTrendChart.value = !show,
    );
  });

  Widget _buildSuperResolution() => Obx(() {
    final type = controller.superResolutionType.value;
    return _menu<SuperResolutionType>(
      tooltip: '超分辨率',
      initialValue: type,
      itemBuilder: (context) => SuperResolutionType.values
          .map(
            (item) => PopupMenuItem<SuperResolutionType>(
              height: 35,
              padding: const EdgeInsets.only(left: 30),
              value: item,
              onTap: () => controller.setShader(item),
              child: Text(item.label, style: _menuTextStyle),
            ),
          )
          .toList(),
      child: _menuLabel(type.label),
    );
  });

  Widget _buildViewPoints(BuildContext context) => Obx(() {
    if (videoDetailController.viewPointList.isEmpty) {
      return const SizedBox.shrink();
    }
    return _iconButton(
      tooltip: '分段信息',
      icon: DisabledIcon(
        disable: !videoDetailController.showVP.value,
        child: const Icon(
          CustomIcons.view_headline_rotate_90,
          size: 22,
          color: Colors.white,
        ),
      ),
      onTap: showViewPoints,
      onLongPress: () {
        Feedback.forLongPress(context);
        videoDetailController.showVP.toggle();
      },
      onSecondaryTap: PlatformUtils.isMobile
          ? null
          : () => videoDetailController.showVP.toggle(),
    );
  });

  Widget _buildEpisode() => _iconButton(
    tooltip: '选集',
    icon: const Icon(Icons.list, size: 22, color: Colors.white),
    onTap: () {
      if (videoDetailController.isFileSource) {
        return;
      }
      // A play-all collection has no single part selector: open the list.
      if (_isPlayAll && !_isPart) {
        showEpisodes?.call(type: null);
        return;
      }
      showEpisodes?.call(
        type: _isSeason
            ? .season
            : _isPgc
            ? .pgc
            : .part,
      );
    },
  );

  Widget _buildFit() => Obx(() {
    final fit = controller.videoFit.value;
    return _menu<VideoFitType>(
      tooltip: '画面比例',
      initialValue: fit,
      itemBuilder: (context) => VideoFitType.values
          .map(
            (item) => PopupMenuItem<VideoFitType>(
              height: 35,
              padding: const EdgeInsets.only(left: 30),
              value: item,
              onTap: () => controller.toggleVideoFit(item),
              child: Text(item.desc, style: _menuTextStyle),
            ),
          )
          .toList(),
      child: _menuLabel(fit.desc),
    );
  });

  Widget _buildAiTranslate() => Obx(() {
    final list = videoDetailController.languages.value;
    if (list == null || list.isEmpty) return const SizedBox.shrink();
    return _menu<String>(
      tooltip: '翻译',
      initialValue: videoDetailController.currLang.value,
      onSelected: videoDetailController.setLanguage,
      itemBuilder: (context) => [
        const PopupMenuItem<String>(
          height: 35,
          value: '',
          child: Text('关闭翻译', style: _menuTextStyle),
        ),
        ...list.map(
          (item) => PopupMenuItem<String>(
            height: 35,
            value: item.lang,
            child: Text(item.title!, style: _menuTextStyle),
          ),
        ),
      ],
      child: SizedBox(
        width: _buttonWidth,
        height: 30,
        child: const Icon(Icons.translate, size: 18, color: Colors.white),
      ),
    );
  });

  Widget _buildSubtitle() => Obx(() {
    if (videoDetailController.subtitles.isEmpty) {
      return const SizedBox.shrink();
    }
    final current = videoDetailController.vttSubtitlesIndex.value;
    return _menu<int>(
      tooltip: '字幕',
      initialValue: current,
      itemBuilder: (context) => [
        PopupMenuItem<int>(
          value: 0,
          height: 35,
          onTap: () => videoDetailController.setSubtitle(0),
          child: const Text('关闭字幕', style: _menuTextStyle),
        ),
        ...videoDetailController.subtitles.mapIndexed((index, item) {
          return PopupMenuItem<int>(
            value: index + 1,
            height: 35,
            onTap: () => videoDetailController.setSubtitle(index + 1),
            child: Text(
              item.lanDoc ?? item.lan,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _menuTextStyle,
            ),
          );
        }),
      ],
      child: SizedBox(
        width: _buttonWidth,
        height: 30,
        child: Icon(
          current == 0
              ? Icons.closed_caption_off_outlined
              : Icons.closed_caption_off_rounded,
          size: 22,
          color: Colors.white,
        ),
      ),
    );
  });

  Widget _buildSpeed() => Obx(() {
    final speed = controller.playbackSpeed;
    return _menu<double>(
      tooltip: '倍速',
      initialValue: speed,
      itemBuilder: (context) => controller.speedList
          .map(
            (item) => PopupMenuItem<double>(
              height: 35,
              padding: const EdgeInsets.only(left: 30),
              value: item,
              onTap: () => controller.setPlaybackSpeed(item),
              child: Text(
                '${item}X',
                style: _menuTextStyle,
                semanticsLabel: '$item倍速',
              ),
            ),
          )
          .toList(),
      child: _menuLabel('${speed}X'),
    );
  });

  Widget _buildQuality() => Obx(() {
    final currentQuality = videoDetailController.currentVideoQa.value;
    final PlayUrlModel videoInfo = videoDetailController.data;
    if (currentQuality == null || videoInfo.dash == null) {
      return const SizedBox.shrink();
    }
    final formats = videoInfo.supportFormats!;
    final availableQualities = videoInfo.dash!.video!.availableVideoQualities;

    return _menu<int>(
      tooltip: '画质',
      initialValue: currentQuality.code,
      itemBuilder: (context) => List.generate(formats.length, (index) {
        final item = formats[index];
        final enabled = availableQualities.contains(item.quality);
        return PopupMenuItem<int>(
          enabled: enabled,
          height: 35,
          padding: const EdgeInsets.only(left: 15, right: 10),
          value: item.quality,
          onTap: () async {
            if (currentQuality.code == item.quality) return;
            final quality = item.quality!;
            final newQuality = VideoQuality.fromCode(quality);
            videoDetailController
              ..plPlayerController.cacheVideoQa = newQuality.code
              ..currentVideoQa.value = newQuality
              ..updatePlayer();
            SmartDialog.showToast('画质已变为：${newQuality.desc}');

            if (!controller.tempPlayerConf) {
              GStorage.setting.put(
                await ConnectivityUtils.isWiFi
                    ? SettingBoxKey.defaultVideoQa
                    : SettingBoxKey.defaultVideoQaCellular,
                quality,
              );
            }
          },
          child: Text(
            item.newDesc ?? item.quality.toString(),
            style: enabled ? _menuTextStyle : _menuDisabledTextStyle,
          ),
        );
      }),
      child: _menuLabel(currentQuality.shortDesc),
    );
  });

  Widget _buildFullscreen() => _iconButton(
    tooltip: isFullScreen ? '退出全屏' : '全屏',
    icon: Icon(
      isFullScreen ? Icons.fullscreen_exit : Icons.fullscreen,
      size: 24,
      color: Colors.white,
    ),
    onTap: () => controller.triggerFullScreen(status: !isFullScreen),
    onSecondaryTap: () => controller.triggerFullScreen(
      status: !isFullScreen,
      inAppFullScreen: true,
    ),
  );
}

class _DanmakuField extends StatelessWidget {
  const _DanmakuField({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Container(
          height: 32,
          padding: const EdgeInsets.fromLTRB(14, 3, 3, 3),
          decoration: const BoxDecoration(
            color: Color(0x29FFFFFF),
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '发个弹幕',
                  maxLines: 1,
                  style: TextStyle(fontSize: 13, color: Color(0xCCFFFFFF)),
                ),
              ),
              Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: AppTheme.of(context).primary,
                  borderRadius: const BorderRadius.all(Radius.circular(13)),
                ),
                child: Text(
                  '发送',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.of(context).onPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
