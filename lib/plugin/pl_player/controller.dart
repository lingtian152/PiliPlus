import 'dart:async' show Completer, StreamSubscription, Timer, unawaited;
import 'dart:convert' show ascii;
import 'dart:io' show Platform;
import 'dart:math' show max, min;
import 'dart:ui' as ui;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/rust_http_engine.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/audio_effect/audio_effect.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_shot/data.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/double_tap_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/duration.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/plugin/pl_player/utils/playback_media.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/asset_utils.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/box_ext.dart';
import 'package:PiliPlus/utils/extension/native_geometry_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:archive/archive.dart' show getCrc32;
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:flutter/services.dart'
    show DeviceOrientation, HapticFeedback, KeyDownEvent;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:native_device_orientation/native_device_orientation.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi show Size, Rectangle;
import 'package:path/path.dart' as path;
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';

typedef PlayCallback = Future<void>? Function();
typedef PlayOwner = ({String tag, Type? type});
typedef PlayerHotReloadCallback = Future<void> Function(String failedUrl);

enum _PlayerControllerLifecycle { active, disposing, disposed }

/// Owns a single media_kit player and the playback state shared by the player
/// view, video detail page and desktop/picture-in-picture entry points.
///
/// The controller is a singleton that keeps reactive UI state ([dataStatus],
/// [isBuffering], [showControls], ...), serializes source changes and exposes
/// small command methods so widgets never touch the media_kit player directly.
class PlPlayerController
    with BlockConfigMixin, AudioEffectMixin, WidgetsBindingObserver {
  Player? _videoPlayerController;
  VideoController? _videoController;

  _PlaybackRequest? _playbackRequest;
  PlayerHotReloadCallback? _onHotReload;
  _PlayerControllerLifecycle _lifecycle = _PlayerControllerLifecycle.active;
  int _lifecycleGeneration = 0;
  int _sourceGeneration = 0;
  Future<void> _sourceLoadQueue = Future<void>.value();
  Future<void>? _nativeDisposeFuture;

  bool get _isActive =>
      _lifecycle == _PlayerControllerLifecycle.active && _playerCount > 0;

  bool _isCurrentSource(int generation) =>
      _isActive && generation == _sourceGeneration;

  bool _proxyFallback = false;
  bool _proxyFallbackPending = false;
  int _playbackRequestGeneration = 0;

  static PlPlayerController? _instance;

  PlayerStatus playerStatus = .paused;

  final Rx<DataStatus> dataStatus = Rx(.none);

  bool hasCompletedInitialLoad = false;

  Duration? seekToPos;
  bool hasToasted = false;
  final RxBool isSeeking = false.obs;

  final RxInt position = RxInt(0);
  final RxInt seekPosition = RxInt(0);
  int get progress =>
      isSeeking.value && hoverDx == null ? seekPosition.value : position.value;

  int get positionInMilliseconds =>
      videoPlayerController?.state.position.inMilliseconds ?? 0;

  final RxInt buffered = RxInt(0);

  final RxInt duration = RxInt(0);

  int durationInMilliseconds = 0;

  void updateDuration(Duration value) {
    final seconds = value.inSeconds;
    if (duration.value != seconds) {
      duration.value = seconds;
    }
    durationInMilliseconds = value.inMilliseconds;
  }

  int _playerCount = 0;

  late double lastPlaybackSpeed = 1.0;
  final RxDouble _playbackSpeed = Pref.playSpeedDefault.obs;
  late final RxDouble _longPressSpeed = Pref.longPressSpeedDefault.obs;

  final RxDouble volume = RxDouble(
    PlatformUtils.isDesktop ? Pref.desktopVolume : 1.0,
  );
  final setSystemBrightness = Pref.setSystemBrightness;

  final RxDouble brightness = (-1.0).obs;

  final RxBool showControls = false.obs;

  final RxBool showBrightnessStatus = false.obs;

  final RxBool longPressStatus = false.obs;

  final RxBool controlsLock = false.obs;

  final RxBool isFullScreen = false.obs;
  bool isLive = false;

  bool _isVertical = false;

  final Rx<VideoFitType> videoFit = Rx(.contain);

  late final RxBool continuePlayInBackground =
      Pref.continuePlayInBackground.obs;

  /// Centralized application lifecycle state shared by every player surface.
  final RxBool isInBackground = false.obs;
  bool _pausedByLifecycle = false;
  bool _detachedShutdownStarted = false;

  bool _autoPlay = false;

  // 记录历史记录
  int? _aid;
  String? _bvid;
  int? cid;
  int? _epid;
  int? _seasonId;
  int? _pgcType;
  VideoType _videoType = VideoType.ugc;
  int _heartDuration = 0;
  int? width;
  int? height;

  late final tryLook = !Accounts.get(AccountType.video).isLogin && Pref.p1080;

  late DataSource dataSource;

  Timer? _timer;

  Box setting = GStorage.setting;

  // final Durations durations;

  String get bvid => _bvid!;

  /// 视频播放速度
  double get playbackSpeed => _playbackSpeed.value;

  // 长按倍速
  double get longPressSpeed => _longPressSpeed.value;

  /// [videoPlayerController] instance of Player
  Player? get videoPlayerController => _videoPlayerController;

  /// [videoController] instance of Player
  VideoController? get videoController => _videoController;

  bool isMuted = false;

  /// 听视频
  late final RxBool onlyPlayAudio = false.obs;

  /// 镜像
  late final RxBool flipX = false.obs;

  late final RxBool flipY = false.obs;

  final RxBool isBuffering = true.obs;

  /// 全屏方向
  // ignore: unnecessary_getters_setters
  bool get isVertical => _isVertical;

  set isVertical(bool value) {
    _isVertical = value;
  }

  /// 弹幕开关
  late final RxBool enableShowDanmaku = Pref.enableShowDanmaku.obs;
  late final RxBool enableShowLiveDanmaku = Pref.enableShowLiveDanmaku.obs;
  RxBool get enableShowDanmakuAdaptive =>
      isLive ? enableShowLiveDanmaku : enableShowDanmaku;

  late final bool autoPiP = Pref.autoPiP;
  bool get isPipMode =>
      (Platform.isAndroid && AndroidHelper.isPipMode) ||
      (PlatformUtils.isDesktop && isDesktopPip);
  late bool isDesktopPip = false;
  late nativeapi.Rectangle _lastWindowBounds;
  static nativeapi.Rectangle? _lastPipBounds;

  nativeapi.Rectangle _adjustPipBounds(
    nativeapi.Rectangle lastRect,
    nativeapi.Size size,
    double aspectRatio,
  ) {
    final lastSize = lastRect.size;
    final lastOrientation = lastSize.orientation;
    final orientation = size.orientation;

    if (lastOrientation != orientation) {
      final double width, height;
      switch (orientation) {
        case .portrait:
          if (lastSize.width > size.height) {
            height = min(lastSize.width, _lastWindowBounds.size.height);
            width = height * aspectRatio;
          } else {
            height = size.height;
            width = size.width;
          }
        case .landscape:
          if (lastSize.height > size.width) {
            width = lastSize.height;
            height = width / aspectRatio;
          } else {
            height = size.height;
            width = size.width;
          }
      }

      return _lastPipBounds = nativeapi.Rectangle(
        x: lastRect.x,
        y: lastRect.y,
        width: width,
        height: height,
      );
    }
    return _lastPipBounds = nativeapi.Rectangle(
      x: lastRect.x,
      y: lastRect.y,
      width: lastSize.width,
      height: lastSize.width / aspectRatio,
    );
  }

  bool updatePipBounds(Window window) {
    if (isDesktopPip) {
      _lastPipBounds = window.bounds;
      return true;
    }
    return false;
  }

  late final showWindowTitleBar = Pref.showWindowTitleBar;
  late final RxBool isAlwaysOnTop = false.obs;
  void setAlwaysOnTop(bool value, {Window? window}) {
    window ??= WindowController.instance.window;
    if (window == null) return;

    isAlwaysOnTop.value = value;
    window.isAlwaysOnTop = value;
  }

  void exitDesktopPip() {
    final window = WindowController.instance.window;
    if (window == null) return;

    isDesktopPip = false;
    if (showWindowTitleBar) window.titleBarStyle = .normal;
    window
      ..minimumSize = DeviceUtils.desktopMinSize
      ..bounds = _lastWindowBounds
      ..aspectRatio = 0;
    setAlwaysOnTop(false, window: window);
  }

  void enterDesktopPip() {
    final window = WindowController.instance.window;
    if (window == null) return;

    if (isFullScreen.value) return;

    isDesktopPip = true;

    _lastWindowBounds = window.bounds;

    if (showWindowTitleBar) window.titleBarStyle = .hidden;

    const shortSide = 280.0;
    const minShortSide = 160.0;
    final nativeapi.Size size;
    final nativeapi.Size minimumSize;
    final state = videoPlayerController!.state;
    int width = state.width;
    int height = state.height;
    if (width == 0) width = this.width ?? 16;
    if (height == 0) height = this.height ?? 9;
    final aspectRatio = width / height;
    if (height > width) {
      size = nativeapi.Size(width: shortSide, height: shortSide / aspectRatio);
      minimumSize = nativeapi.Size(
        width: minShortSide,
        height: minShortSide / aspectRatio,
      );
    } else {
      size = nativeapi.Size(width: shortSide * aspectRatio, height: shortSide);
      minimumSize = nativeapi.Size(
        width: minShortSide * aspectRatio,
        height: minShortSide,
      );
    }

    window.minimumSize = minimumSize;
    setAlwaysOnTop(true, window: window);
    if (_lastPipBounds != null) {
      window.bounds = _adjustPipBounds(_lastPipBounds!, size, aspectRatio);
    } else {
      window.contentSize = size;
    }
    window.aspectRatio = aspectRatio;
  }

  void toggleDesktopPip() {
    if (isDesktopPip) {
      exitDesktopPip();
    } else {
      enterDesktopPip();
    }
  }

  late bool _isAutoEnterPip = false;
  bool get isAutoEnterPip => _isAutoEnterPip;

  static bool get _isCurrVideoPage {
    final routing = Get.routing;
    if (routing.route is! GetPageRoute) {
      return false;
    }
    return _isVideoPage(routing.current);
  }

  static bool _isVideoPage(String routeName) {
    return routeName == '/videoV' || routeName == '/liveRoom';
  }

  void enterPip({bool autoEnter = false}) {
    if (videoPlayerController case NativePlayer(:final state)) {
      if (Platform.isIOS) {
        if (videoController?.id.value case final textureId?) {
          IOSPipHelper.enter(
            textureId,
            width: state.width == 0 ? width : state.width,
            height: state.height == 0 ? height : state.height,
            autoEnter: autoEnter,
            state: _iosPipState(state),
          );
        }
        return;
      }
      PageUtils.enterPip(
        autoEnter: autoEnter,
        width: state.width == 0 ? width : state.width,
        height: state.height == 0 ? height : state.height,
        isLive: isLive,
        isPlaying: playerStatus.isPlaying,
      );
    }
  }

  void _disableAutoEnterPip() {
    if (_isAutoEnterPip) {
      if (Platform.isIOS) {
        IOSPipHelper.disableAutoEnter();
      } else {
        PiliAndroidHelper.disableAutoEnterPip();
      }
    }
  }

  Map<String, Object> _iosPipState(PlayerState state, [Duration? position]) {
    return {
      'isPlaying': playerStatus.isPlaying,
      'isBuffering': isBuffering.value,
      'isLive': isLive,
      'position': (position ?? state.position).inMilliseconds,
      'duration': durationInMilliseconds,
      'speed': state.rate,
    };
  }

  void _updateIOSPip([Duration? position]) {
    if (Platform.isIOS && IOSPipHelper.needsUpdate) {
      if (_videoPlayerController case final player?) {
        IOSPipHelper.update(_iosPipState(player.state, position));
      }
    }
  }

  // 弹幕相关配置
  late final enableTapDm = PlatformUtils.isMobile && Pref.enableTapDm;
  late RuleFilter filters = Pref.danmakuFilterRule;
  // 关联弹幕控制器
  DanmakuController<DanmakuExtra>? danmakuController;
  bool showDanmaku = true;
  Set<int> dmState = <int>{};
  late final mergeDanmaku = Pref.mergeDanmaku;
  late final String midHash = getCrc32(
    ascii.encode(Accounts.main.mid.toString()),
    0,
  ).toRadixString(16);
  late final RxDouble danmakuOpacity = Pref.danmakuOpacity.obs;

  late List<double> speedList = Pref.speedList;
  late bool enableAutoLongPressSpeed = Pref.enableAutoLongPressSpeed;
  late final showControlDuration = Pref.enableLongShowControl
      ? const Duration(seconds: 30)
      : const Duration(seconds: 3);
  // 字幕
  late double subtitleFontScale = Pref.subtitleFontScale;
  late double subtitleFontScaleFS = Pref.subtitleFontScaleFS;
  late int subtitlePaddingH = Pref.subtitlePaddingH;
  int? tmpSubtitlePaddingB;
  late int subtitlePaddingB = Pref.subtitlePaddingB;
  late double subtitleBgOpacity = Pref.subtitleBgOpacity;
  final bool showVipDanmaku = Pref.showVipDanmaku; // loop unswitching
  late double subtitleStrokeWidth = Pref.subtitleStrokeWidth;
  late int subtitleFontWeight = Pref.subtitleFontWeight;

  // settings
  late final showFSActionItem = Pref.showFSActionItem;
  late final enableShrinkVideoSize = Pref.enableShrinkVideoSize;
  late final darkVideoPage = Pref.darkVideoPage;
  late final enableSlideVolumeBrightness = Pref.enableSlideVolumeBrightness;
  late final enableSlideFS = Pref.enableSlideFS;
  late final enableScrollVolume = Pref.enableScrollVolume;
  late final enableDragSubtitle = Pref.enableDragSubtitle;
  late final fastForBackwardInSeconds = Pref.fastForBackwardDuration;
  late final fastForBackwardDuration = Duration(
    seconds: fastForBackwardInSeconds,
  );

  late final horizontalSeasonPanel = Pref.horizontalSeasonPanel;
  late final preInitPlayer = Pref.preInitPlayer;
  late final showRelatedVideo = Pref.showRelatedVideo;
  late final showVideoReply = Pref.showVideoReply;
  late final showBangumiReply = Pref.showBangumiReply;
  late final reverseFromFirst = Pref.reverseFromFirst;
  late final horizontalPreview = Pref.horizontalPreview;
  late final showDmChart = Pref.showDmChart;
  late final showViewPoints = Pref.showViewPoints;
  late final showFsScreenshotBtn = Pref.showFsScreenshotBtn;
  late final showFsLockBtn = Pref.showFsLockBtn;
  late final keyboardControl = Pref.keyboardControl;
  late final uiScale = Pref.uiScale;

  late final bool autoEnterFullScreen = Pref.autoEnterFullScreen;
  late final bool autoExitFullscreen = Pref.autoExitFullscreen;
  late final bool autoPlayEnable = Pref.autoPlayEnable;
  late final bool enableVerticalExpand = Pref.enableVerticalExpand;
  late final bool pipNoDanmaku = Pref.pipNoDanmaku;

  late final bool tempPlayerConf = Pref.tempPlayerConf;

  late int? cacheVideoQa = PlatformUtils.isMobile || Platform.isLinux
      ? null
      : Pref.defaultVideoQa;
  late int cacheAudioQa = Pref.defaultAudioQa;
  bool enableHeart = true;
  late final String? hwdec = Pref.enableHA ? Pref.hardwareDecoding : null;

  late final progressType = Pref.btmProgressBehavior;
  late final enableQuickDouble = Pref.enableQuickDouble;
  late final fullScreenGestureReverse = Pref.fullScreenGestureReverse;

  late final isRelative = Pref.useRelativeSlide;
  late final offset = isRelative
      ? Pref.sliderDuration / 100
      : Pref.sliderDuration * 1000;

  num get sliderScale => isRelative ? durationInMilliseconds * offset : offset;

  // 播放顺序相关
  late PlayRepeat playRepeat = Pref.playRepeat;

  TextStyle get subTitleStyle => TextStyle(
    height: 1.5,
    fontSize:
        16 * (isFullScreen.value ? subtitleFontScaleFS : subtitleFontScale),
    letterSpacing: 0.1,
    wordSpacing: 0.1,
    color: Colors.white,
    fontWeight: FontWeight.values[subtitleFontWeight],
    backgroundColor: subtitleBgOpacity == 0
        ? null
        : Colors.black.withValues(alpha: subtitleBgOpacity),
  );

  late final Rx<SubtitleViewConfiguration> subtitleConfig = getSubConfig.obs;

  SubtitleViewConfiguration get getSubConfig {
    final subTitleStyle = this.subTitleStyle;
    return SubtitleViewConfiguration(
      style: subTitleStyle,
      strokeStyle: subtitleBgOpacity == 0
          ? subTitleStyle.copyWith(
              color: null,
              background: null,
              backgroundColor: null,
              foreground: Paint()
                ..color = Colors.black
                ..style = PaintingStyle.stroke
                ..strokeWidth = subtitleStrokeWidth,
            )
          : null,
      padding: EdgeInsets.only(
        left: subtitlePaddingH.toDouble(),
        right: subtitlePaddingH.toDouble(),
        bottom: subtitlePaddingB.toDouble(),
      ),
      textScaleFactor: 1,
    );
  }

  void updateSubtitleStyle() {
    subtitleConfig.value = getSubConfig;
  }

  void onUpdatePadding(EdgeInsets padding) {
    tmpSubtitlePaddingB = null;
    subtitlePaddingB = padding.bottom.round().clamp(0, 200);
    updateSubtitleStyle();
    putSubtitleSettings();
  }

  static PlPlayerController? get instance => _instance;

  static bool instanceExists() {
    return _instance != null;
  }

  static void setPlayCallBack(
    PlayCallback? playCallBack, {
    PlayOwner? playOwner,
  }) {
    _playCallBack = playCallBack;
    _playOwner = playOwner;
  }

  static PlayOwner? _playOwner;
  static PlayOwner? get playOwner => _playOwner;
  static PlayCallback? _playCallBack;

  static Future<void>? playIfExists() {
    return _playCallBack?.call();
  }

  // try to get PlayerStatus
  static PlayerStatus? getPlayerStatusIfExists() {
    return _instance?.playerStatus;
  }

  static Future<void>? pauseIfExists({
    bool notify = true,
    bool isInterrupt = false,
  }) {
    if (_instance?.playerStatus.isPlaying ?? false) {
      return _instance?.pause(notify: notify, isInterrupt: isInterrupt);
    }
    return null;
  }

  static Future<void>? seekToIfExists(Duration position) {
    return _instance?.seekTo(position);
  }

  static double? getVolumeIfExists() {
    return _instance?.volume.value;
  }

  static Future<void>? setVolumeIfExists(
    double volumeNew, {
    bool showIndicator = true,
  }) {
    return _instance?.setVolume(volumeNew, showIndicator: showIndicator);
  }

  Box video = GStorage.video;

  bool visible = true;

  DeviceOrientation? _orientation;
  late final checkIsAutoRotate = Platform.isAndroid && mode != .gravity;
  // Canceled by [_stopOrientationListener] during dispose.
  // ignore: cancel_subscriptions
  StreamSubscription<OrientationParams>? _orientationListener;

  void _stopOrientationListener() {
    final listener = _orientationListener;
    _orientationListener = null;
    if (listener != null) unawaited(listener.cancel());
  }

  void _onOrientationChanged(OrientationParams param) {
    _orientation = param.orientation;
    if (Platform.isIOS && !visible) return;
    if (controlsLock.value) return;
    final orientation = param.orientation;
    final isFullScreen = this.isFullScreen.value;
    if (checkIsAutoRotate &&
        param.isAutoRotate != true &&
        (!isFullScreen ||
            _isVertical ||
            orientation == .portraitUp ||
            orientation == .portraitDown)) {
      return;
    }
    switch (orientation) {
      case .portraitUp:
        if (!horizontalScreen && !_isVertical && isFullScreen) {
          if (!isManualFS) {
            triggerFullScreen(status: false, orientation: orientation);
          }
        } else {
          portraitUpMode();
        }
      case .portraitDown:
        if (!horizontalScreen) return;
        portraitDownMode();
      case .landscapeLeft:
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeLeftMode();
        }
      case .landscapeRight:
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeRightMode();
        }
    }
  }

  // 添加一个私有构造函数
  PlPlayerController._() {
    WidgetsBinding.instance.addObserver(this);
    if (PlatformUtils.isMobile && !DeviceUtils.isChromeOS) {
      _orientationListener = NativeDeviceOrientationPlatform.instance
          .onOrientationChanged(
            checkIsAutoRotate: checkIsAutoRotate,
            angleDegrees: Platform.isAndroid ? Pref.angleDegrees : null,
          )
          .listen(_onOrientationChanged);
    }

    if (!Accounts.heartbeat.isLogin || Pref.historyPause) {
      enableHeart = false;
    }

    if (Platform.isAndroid && autoPiP) {
      if (DeviceUtils.sdkInt < 31) {
        final func = Runnable.implement($Runnable(run: _onUserLeaveHint));
        AndroidHelper$ToDart.onUserLeaveHint = func;
        func.release();
      } else {
        _isAutoEnterPip = true;
      }
    } else if (Platform.isIOS && autoPiP && IOSPipHelper.isAvailable) {
      _isAutoEnterPip = true;
    }
  }

  void _onUserLeaveHint() {
    if (playerStatus.isPlaying && _isCurrVideoPage) {
      enterPip();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // "inactive" also occurs for transient system UI (for example, the
    // notification shade). Do not restore video until the app is resumed.
    if (state == .inactive) return;
    final enteringBackground = state != .resumed;

    // PiP owns its rendering lifecycle independently from the app window.
    if (isPipMode || (Platform.isIOS && IOSPipHelper.isActive)) {
      isInBackground.value = false;
      return;
    }

    if (state == .detached && !continuePlayInBackground.value) {
      isInBackground.value = true;
      unawaited(_shutdownAfterDetach());
      return;
    }

    if (isInBackground.value == enteringBackground) return;
    isInBackground.value = enteringBackground;

    final player = _videoPlayerController;
    if (enteringBackground) {
      unawaited(WakelockPlus.disable());
      _timer?.cancel();
      _timer = null;
      volumeTimer?.cancel();
      volumeTimer = null;
      volumeIndicator.value = false;
      cancelLongPressTimer();
      if (player == null || !player.state.playing) {
        if (state == .detached && !continuePlayInBackground.value) {
          unawaited(_shutdownAfterDetach());
        }
        return;
      }

      if (!continuePlayInBackground.value) {
        _pausedByLifecycle = true;
        unawaited(pause(fromLifecycle: true));
      } else if (!onlyPlayAudio.value) {
        // mpv's vid=no disables video decoding while preserving the audio
        // stream and current playback position.
        try {
          player.setProperty('vid', 'no');
        } on Object {
          // Keep audio playback working on backends without runtime track
          // switching support.
        }
      }
      return;
    }

    if (player != null && !onlyPlayAudio.value) {
      try {
        player.setProperty('vid', 'auto');
      } on Object {
        // A backend may not support runtime track switching.
      }
    }
    if (_pausedByLifecycle) {
      _pausedByLifecycle = false;
      if (player != null && !player.state.playing) {
        play();
      }
    } else if (player?.state.playing == true) {
      unawaited(WakelockPlus.enable());
    }
  }

  /// Public entry used by the application shutdown coordinator.
  /// Background audio owns the player lifetime and must not be torn down here.
  Future<void> shutdownForAppExit() {
    if (continuePlayInBackground.value) return Future<void>.value();
    return _shutdownAfterDetach();
  }

  Future<void> _shutdownAfterDetach() async {
    if (_detachedShutdownStarted ||
        _lifecycle != _PlayerControllerLifecycle.active) {
      return;
    }
    _detachedShutdownStarted = true;
    final player = _videoPlayerController;
    if (player?.state.playing == true) {
      await pause();
    }

    // A detached app with background playback disabled is an explicit
    // shutdown, not a normal page release. Bypass the page reference count so
    // every playback owner and native resource is torn down exactly once.
    _isCloseAll = true;
    dispose();

    // Wait for in-flight source operations and the native player to finish
    // releasing before tearing down the app-level audio-session listener.
    await _nativeDisposeFuture;
    await disposeAudioSessionHandler();
    // Stop Rust-owned background services only after playback resources settle.
    RustHttpEngine.shutdown();
  }

  // 获取实例 传参
  static PlPlayerController getInstance({bool isLive = false}) {
    // 如果实例尚未创建，则创建一个新实例
    final instance = (_instance ??= PlPlayerController._())..isLive = isLive;
    final lifecycle = RustHttpEngine.processPlayerLifecycle(
      event: 'acquire',
    );
    instance._playerCount =
        (lifecycle?['player_count'] as int?) ?? (instance._playerCount + 1);
    return instance;
  }

  bool _processing = false;
  bool get processing => _processing;

  // offline
  bool get isFileSource => dataSource is FileSource;

  // 初始化资源
  Future<void> setDataSource(
    DataSource dataSource, {
    bool isLive = false,
    bool autoplay = true,
    // 初始化播放位置
    Duration? seekTo,
    // 初始化播放速度
    double speed = 1.0,
    int? width,
    int? height,
    Duration? duration,
    // 方向
    bool? isVertical,
    // 记录历史记录
    int? aid,
    String? bvid,
    int? cid,
    int? epid,
    int? seasonId,
    int? pgcType,
    VideoType? videoType,
    VoidCallback? onInit,
    Volume? volume,
    bool autoFullScreenFlag = false,
    int? rotate,
    PlayerHotReloadCallback? onHotReload,
  }) async {
    if (!_isActive) return;
    final generation = ++_sourceGeneration;
    final lifecycleGeneration = _lifecycleGeneration;
    bool isCurrent() =>
        _isActive &&
        generation == _sourceGeneration &&
        lifecycleGeneration == _lifecycleGeneration;

    try {
      _processing = true;
      _retryTimer?.cancel();
      _retryTimer = null;
      RustHttpEngine.resetPlayerHeartbeat(0);
      this.isLive = isLive;
      _videoType = videoType ?? VideoType.ugc;
      this.width = width;
      this.height = height;
      this.dataSource = dataSource;
      _onHotReload = onHotReload;
      _autoPlay = autoplay;
      // 初始化数据加载状态
      dataStatus.value = DataStatus.loading;
      // 初始化全屏方向
      _isVertical = isVertical ?? false;
      _aid = aid;
      _bvid = bvid;
      this.cid = cid;
      _epid = epid;
      _seasonId = seasonId;
      _pgcType = pgcType;

      if (showSeekPreview) {
        _clearPreview();
      }
      cancelLongPressTimer();
      if (_videoPlayerController != null &&
          _videoPlayerController!.state.playing) {
        await pause(notify: false);
      }

      if (!isCurrent()) return;
      // Serialize source replacement so an older open cannot overtake a newer one.
      await _createVideoController(
        dataSource,
        seekTo,
        volume,
        rotate,
        generation,
      );

      if (!isCurrent()) return;
      if (_playerCount == 0) {
        _removeListeners();
        await _videoPlayerController?.dispose();
        _videoPlayerController = null;
        _videoController = null;
        return;
      }

      updateDuration(duration ?? _videoPlayerController!.state.duration);
      position.value = buffered.value = seekTo?.inSeconds ?? 0;

      if (!isCurrent()) return;
      hasCompletedInitialLoad = true;
      dataStatus.value = .loaded;

      if (autoFullScreenFlag && autoEnterFullScreen) {
        triggerFullScreen(status: true);
      }

      await _initializePlayer();
      if (!isCurrent()) return;
      onInit?.call();
    } catch (err, stackTrace) {
      if (!isCurrent()) return;
      hasCompletedInitialLoad = true;
      dataStatus.value = DataStatus.error;
      if (kDebugMode) {
        debugPrint(stackTrace.toString());
        debugPrint('plPlayer err:  $err');
      }
    } finally {
      if (generation == _sourceGeneration &&
          lifecycleGeneration == _lifecycleGeneration) {
        _processing = false;
      }
    }
  }

  String? shadersDirPath;
  Future<String> get copyShadersToExternalDirectory async {
    if (shadersDirPath != null) {
      return shadersDirPath!;
    }

    return shadersDirPath = await AssetUtils.getOrCopy(
      'assets/shaders',
      Assets.mpvAnime4KShaders.followedBy(Assets.mpvAnime4KShadersLite),
      path.join(appSupportDirPath, 'anime_shaders'),
    );
  }

  late final isAnim = _pgcType == 1 || _pgcType == 4;
  late final Rx<SuperResolutionType> superResolutionType =
      (isAnim ? Pref.superResolutionType : SuperResolutionType.disable).obs;
  Future<void> setShader([SuperResolutionType? type, NativePlayer? pp]) async {
    if (type == null) {
      type = superResolutionType.value;
    } else {
      superResolutionType.value = type;
      if (isAnim && !tempPlayerConf) {
        setting.put(SettingBoxKey.superResolutionType, type.index);
      }
    }
    pp ??= _videoPlayerController!;
    switch (type) {
      case SuperResolutionType.disable:
        return pp.command(const ['change-list', 'glsl-shaders', 'clr', '']);
      case SuperResolutionType.efficiency:
        return pp.command([
          'change-list',
          'glsl-shaders',
          'set',
          PathUtils.buildShadersAbsolutePath(
            await copyShadersToExternalDirectory,
            Assets.mpvAnime4KShadersLite,
          ),
        ]);
      case SuperResolutionType.quality:
        return pp.command([
          'change-list',
          'glsl-shaders',
          'set',
          PathUtils.buildShadersAbsolutePath(
            await copyShadersToExternalDirectory,
            Assets.mpvAnime4KShaders,
          ),
        ]);
    }
  }

  Future<Player> _initPlayer() async {
    assert(_videoPlayerController == null);
    final opt = {
      'video-sync': Pref.videoSync,
      if (Pref.frameInterpolation) ...{
        'interpolation': 'yes',
        'tscale': 'oversample',
      },
      if (Platform.isAndroid) 'ao': Pref.audioOutput,
    };
    final autosync = Pref.autosync;
    if (autosync != '0') {
      opt['autosync'] = autosync;
    }

    final player = await Player.create(
      configuration: PlayerConfiguration(
        logLevel: kDebugMode ? .warn : .error,
        options: opt,
      ),
    );

    try {
      // >100% 的音量走 af 增益+限幅，避免直接放大 mpv volume 导致削波
      await setVolumeCapped(
        player,
        PlatformUtils.isMobile ? Pref.playerVolume / 100 : volume.value,
      );
      assert(_videoController == null);
      final videoController = await VideoController.create(
        player,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: hwdec != null,
          androidAttachSurfaceAfterVideoParameters: false,
          hwdec: hwdec,
        ),
      );
      _videoController = videoController;
      if (Platform.isAndroid) {
        // Avoid sizing the surface using mpv's idle window between media loads.
        player.setProperty('force-window', 'no');
      }
      player.setMediaHeader(
        userAgent: BrowserUa.pc,
        referer: HttpString.baseUrl,
      );
      _startListeners(player);
      return player;
    } catch (_) {
      _removeListeners();
      _videoController = null;
      await player.dispose();
      rethrow;
    }
  }

  Map<String, String> get buffer => Pref.initBuffer(
    playbackSpeed: _playbackSpeed.value,
    audioOnly: onlyPlayAudio.value,
  );
  Map<String, String> get liveBuffer => Pref.initLiveBuffer(
    audioOnly: onlyPlayAudio.value,
  );

  // 配置播放器
  Future<void> _createVideoController(
    DataSource dataSource,
    Duration? seekTo,
    Volume? volume,
    int? rotate,
    int generation,
  ) async {
    final previous = _sourceLoadQueue;
    final completer = Completer<void>();
    _sourceLoadQueue = completer.future;
    try {
      await previous;
      if (!_isCurrentSource(generation)) return;
      await _createVideoControllerInternal(
        dataSource,
        seekTo,
        volume,
        rotate,
        generation,
      );
    } finally {
      completer.complete();
    }
  }

  Future<void> _createVideoControllerInternal(
    DataSource dataSource,
    Duration? seekTo,
    Volume? volume,
    int? rotate,
    int generation,
  ) async {
    if (!_isCurrentSource(generation)) return;
    isBuffering.value = false;
    _heartDuration = 0;
    danmakuController?.clear();

    var player = _videoPlayerController;

    if (player == null) {
      player = await _initPlayer();
      if (!_isCurrentSource(generation)) {
        _removeListeners();
        await player.dispose();
        _videoController = null;
        return;
      }
      if (_playerCount == 0) {
        _removeListeners();
        await player.dispose();
        player = null;
        _videoController = null;
        return;
      }
      _videoPlayerController = player;
      if (isAnim && superResolutionType.value != .disable) {
        await setShader();
      }
    }

    final Map<String, String> extras = {
      if (dataSource is FileSource)
        'cache': 'no'
      else if (isLive)
        ...liveBuffer
      else
        ...buffer,
      'video-rotate': ?rotate?.toString(),
    };

    final sourceAudio = dataSource.audioSource;
    if (sourceAudio != null && sourceAudio.isNotEmpty) {
      audioFilterExtras(volume, map: extras);
    }

    final request = _PlaybackRequest(
      dataSource: dataSource,
      extras: extras,
      seekTo: seekTo,
      onlyPlayAudio: onlyPlayAudio.value,
      isLive: isLive,
      isFileSource: dataSource is FileSource,
    );
    _playbackRequest = request;
    _playbackRequestGeneration = generation;
    _proxyFallback = false;
    _proxyFallbackPending = false;

    assert(!isLive || seekTo == null);
    if (!_isCurrentSource(generation)) return;
    try {
      await _openMedia(
        player,
        _buildMedia(request, useProxy: false, start: seekTo),
        play: false,
      );
    } on Object {
      await _retryWithProxy(generation: generation, inSourceQueue: true);
    }
  }

  static const _mediaHeaders = {
    'user-agent': BrowserUa.pc,
    'referer': HttpString.baseUrl,
    // Ask CDN/proxies to revalidate instead of reusing a stale media response.
    // mpv's in-memory playback buffer remains enabled independently.
    'cache-control': 'no-store',
    'pragma': 'no-cache',
  };

  /// Builds the media played by mpv. Network sources start with their direct
  /// CDN URL; [useProxy] is only used for the one-shot proxy fallback.
  Media _buildMedia(
    _PlaybackRequest request, {
    required bool useProxy,
    Duration? start,
  }) {
    var video = request.dataSource.videoSource;
    var audio = request.dataSource.audioSource;
    final rustPlan = RustHttpEngine.planPlayerMedia(
      video: video,
      audio: audio,
      onlyPlayAudio: request.onlyPlayAudio,
      useProxy: useProxy,
      isLive: request.isLive,
      headers: _mediaHeaders,
    );
    final plannedUri = rustPlan?['uri'];
    if (plannedUri is String) {
      return Media(
        plannedUri,
        start: start,
        extras: request.extras.isEmpty ? null : request.extras,
      );
    }

    // Compatibility path for older native libraries without the Rust planner.
    if (useProxy && !request.isLive && !PlaybackMedia.isHls(video)) {
      final hasAudio = audio != null && audio.isNotEmpty;
      if (!request.onlyPlayAudio || !hasAudio) {
        final proxiedVideo = RustHttpEngine.proxyUrl(
          video,
          headers: _mediaHeaders,
        );
        if (proxiedVideo == null) {
          throw StateError('Rust streaming proxy is unavailable');
        }
        video = proxiedVideo;
      }
      if (hasAudio) {
        final proxiedAudio = RustHttpEngine.proxyUrl(
          audio,
          headers: _mediaHeaders,
        );
        if (proxiedAudio == null) {
          throw StateError('Rust streaming proxy is unavailable');
        }
        audio = proxiedAudio;
      }
    }

    return Media(
      PlaybackMedia.combine(
        video: video,
        audio: audio,
        onlyPlayAudio: request.onlyPlayAudio,
      ),
      start: start,
      extras: request.extras.isEmpty ? null : request.extras,
    );
  }

  /// mpv Media does not carry per-item HTTP headers in this media-kit fork.
  /// Set them on the player immediately before opening a network source instead.
  Future<void> _openMedia(
    Player player,
    Media media, {
    required bool play,
  }) async {
    try {
      if (!media.uri.startsWith('http://') &&
          !media.uri.startsWith('https://') &&
          !media.uri.startsWith('edl://')) {
        await player.open(media, play: play);
        return;
      }
      player.setMediaHeader(
        userAgent: BrowserUa.pc,
        referer: HttpString.baseUrl,
        headers: const {
          'cache-control': 'no-store',
          'pragma': 'no-cache',
        },
      );
    } on Object {
      // Older mpv builds may reject runtime header updates; keep playback usable.
    }
    await player.open(media, play: play);
  }

  Map<String, Object?>? _playerErrorPolicy(String event) {
    final request = _playbackRequest;
    return RustHttpEngine.processPlayerErrorPolicy(
      event: event,
      isLive: request?.isLive ?? isLive,
      isNetwork: request?.dataSource is NetworkSource,
      isHls: request == null
          ? false
          : PlaybackMedia.isHls(request.dataSource.videoSource),
      proxyFallback: _proxyFallback,
      proxyFallbackPending: _proxyFallbackPending,
    );
  }

  bool _shouldTryProxy(String event) {
    final policy = _playerErrorPolicy(event);
    if (policy != null) return policy['retry_with_proxy'] == true;

    // Compatibility fallback for platforms without the Rust cdylib.
    if (_proxyFallback || _proxyFallbackPending) return false;
    final request = _playbackRequest;
    if (request == null || request.isLive) return false;
    if (request.dataSource is! NetworkSource) return false;
    if (PlaybackMedia.isHls(request.dataSource.videoSource)) return false;
    if (!RustHttpEngine.isAvailable) return false;
    return event.startsWith('Failed to open https://') ||
        event.startsWith('Can not open external file https://') ||
        event.startsWith('tcp: ffurl_read returned ');
  }

  Future<void> _retryWithProxy({
    required int generation,
    bool inSourceQueue = false,
  }) async {
    if (!inSourceQueue) {
      // Serialize proxy fallback with source replacement in both directions.
      final previous = _sourceLoadQueue;
      final completer = Completer<void>();
      _sourceLoadQueue = completer.future;
      try {
        await previous;
        await _retryWithProxy(
          generation: generation,
          inSourceQueue: true,
        );
      } finally {
        completer.complete();
      }
      return;
    }
    if (!_isCurrentSource(generation) ||
        generation != _playbackRequestGeneration) {
      return;
    }
    final request = _playbackRequest;
    final player = _videoPlayerController;
    if (request == null || player == null) return;
    if (_proxyFallback || _proxyFallbackPending) return;
    _proxyFallback = true;
    _proxyFallbackPending = true;
    try {
      final position = player.state.position;
      if (!_isCurrentSource(generation) ||
          !identical(player, _videoPlayerController) ||
          !identical(request, _playbackRequest)) {
        return;
      }
      final start = position > Duration.zero ? position : request.seekTo;
      await _openMedia(
        player,
        _buildMedia(request, useProxy: true, start: start),
        play: true,
      );
    } on Object {
      if (_isCurrentSource(generation) &&
          generation == _playbackRequestGeneration) {
        _scheduleRefresh();
      }
    } finally {
      if (generation == _playbackRequestGeneration) {
        _proxyFallbackPending = false;
      }
    }
  }

  bool _isProxyOpenFailure(String event) {
    final policy = _playerErrorPolicy(event);
    if (policy != null) return policy['proxy_open_failure'] == true;
    return event.startsWith('Failed to open http://127.0.0.1:') ||
        event.startsWith('Can not open external file http://127.0.0.1:');
  }

  /// Reopens the current media after a playback error.
  ///
  /// The refresh is serialized with source replacement and proxy fallback via
  /// [_sourceLoadQueue], so an older retry can never overtake a newer source.
  Future<void>? refreshPlayer() {
    if (_refreshInFlight || !_isActive || dataSource is FileSource) {
      return null;
    }
    final player = _videoPlayerController;
    if (player == null || player.current.isEmpty) {
      return null;
    }

    _refreshInFlight = true;
    final generation = _sourceGeneration;
    final previous = _sourceLoadQueue;
    final completer = Completer<void>();
    _sourceLoadQueue = completer.future;

    Future<void> run() async {
      try {
        await previous;
        if (!_isActive || generation != _sourceGeneration) return;
        final currentPlayer = _videoPlayerController;
        if (currentPlayer == null) return;

        final request = _playbackRequest;
        if (request != null) {
          _proxyFallback = false;
          final start = isLive ? null : currentPlayer.state.position;
          await _openMedia(
            currentPlayer,
            _buildMedia(request, useProxy: false, start: start),
            play: true,
          );
          return;
        }
        if (currentPlayer.current.isEmpty) return;
        var media = currentPlayer.current.last;
        if (!isLive) {
          media = media.copyWith(start: currentPlayer.state.position);
        }
        await currentPlayer.open(media, play: true);
      } finally {
        completer.complete();
        _refreshInFlight = false;
      }
    }

    return run();
  }

  // 开始播放
  Future<void> _initializePlayer() async {
    if (_instance == null) return;
    // 设置倍速
    if (_videoPlayerController != null) {
      final speed = isLive ? 1.0 : playbackSpeed;
      if (_videoPlayerController!.state.rate != speed) {
        await setPlaybackSpeed(speed);
      }
    }
    _initVideoFit();

    // 自动播放
    if (_autoPlay) {
      playIfExists();
    }
  }

  List<StreamSubscription>? _subscriptions;
  Timer? _retryTimer;
  bool _refreshInFlight = false;
  bool _hotReloadInFlight = false;

  /// Reloads the current media after a fatal playback error.
  ///
  /// Only one refresh may run at a time, and failures are reported instead of
  /// escaping from the stream listener and breaking the player UI.
  Future<void> _refreshSafely() async {
    if (_refreshInFlight || _hotReloadInFlight || !_isActive) return;
    final onHotReload = _onHotReload;
    if (onHotReload != null && dataSource is NetworkSource) {
      _hotReloadInFlight = true;
    }
    try {
      if (onHotReload != null && dataSource is NetworkSource) {
        await onHotReload(dataSource.videoSource);
      } else {
        final future = refreshPlayer();
        if (future != null) await future;
      }
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('plPlayer refresh failed: $error\n$stackTrace');
      } else {
        Utils.reportError('plPlayer refresh failed: $error\n$stackTrace');
      }
    } finally {
      _hotReloadInFlight = false;
    }
  }

  void _scheduleRefresh() {
    if (!_isActive) return;
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 3), () {
      _retryTimer = null;
      if (!_isActive) return;
      // A source open may still be serialized; wait for it instead of racing.
      if (_processing) {
        _scheduleRefresh();
        return;
      }
      unawaited(_refreshSafely());
    });
  }

  final Set<ValueChanged<Duration>> _positionListeners = {};
  final Set<ValueChanged<PlayerStatus>> _statusListeners = {};

  Timer? _wakeLockTimer;

  void _startWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = Timer(
      const Duration(milliseconds: 500),
      _stopWakeLock,
    );
  }

  void _stopWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = null;
  }

  void _stopWakeLock() {
    WakelockPlus.disable();
    _updatePlaybackState(debugLabel: 'onVideoPaused');
  }

  /// Keeps lifecycle transition decisions in the Rust player core.
  /// The Dart fallback preserves behavior when the native library is absent.
  void _transitionPlayerStatus(String event) {
    final next = RustHttpEngine.processPlayerState(
      event: event,
    );
    playerStatus = switch (next) {
      'playing' => .playing,
      'paused' => .paused,
      'completed' => .completed,
      _ => switch (event) {
        'play' => .playing,
        'pause' => .paused,
        'complete' => .completed,
        'toggle' => playerStatus.isPlaying ? .paused : .playing,
        _ => playerStatus,
      },
    };
  }

  void _updatePlaybackState({Duration? position, String? debugLabel}) {
    videoPlayerServiceHandler?.onUpdateState(
      playerStatus,
      isBuffering.value,
      isLive,
      position: position ?? _videoPlayerController!.state.position,
      speed: playbackSpeed,
      debugLabel: debugLabel,
    );
    _updateIOSPip(position);
  }

  /// 播放事件监听
  void _startListeners(NativePlayer player) {
    assert(_subscriptions == null);
    final lifecycleGeneration = _lifecycleGeneration;
    bool isCurrent() =>
        _isActive && lifecycleGeneration == _lifecycleGeneration;
    final stream = player.stream;
    _subscriptions = [
      /// playing
      stream.playing.listen((bool playing) {
        if (!isCurrent()) return;
        if (playing) {
          _transitionPlayerStatus('play');
          _stopWakeLockTimer();
          _updatePlaybackState();
          WakelockPlus.enable();

          if (_isAutoEnterPip) {
            if (_isCurrVideoPage) {
              enterPip(autoEnter: true);
            } else {
              _disableAutoEnterPip();
            }
          }
        } else {
          _transitionPlayerStatus('pause');
          _startWakeLockTimer();
          _disableAutoEnterPip();
          _updateIOSPip();
        }

        for (final element in _statusListeners) {
          element(playing ? .playing : .paused);
        }

        final seconds = videoPlayerController!.state.position.inSeconds;
        if (seconds != 0) {
          makeHeartBeat(seconds, type: .status);
        }
      }),

      ///completed
      stream.completed.listen((bool completed) {
        if (!isCurrent()) return;
        if (completed) {
          _transitionPlayerStatus('complete');
          _startWakeLockTimer();

          for (final element in _statusListeners) {
            element(.completed);
          }

          makeHeartBeat(-1, type: .completed);
        }
      }),

      /// position
      stream.position.listen((Duration position) {
        if (!isCurrent()) return;
        final policy = RustHttpEngine.processPlayerProgress(
          previousSeconds: this.position.value,
          positionMilliseconds: position.inMilliseconds,
          isPlaying: playerStatus.isPlaying,
        );
        final posInSeconds =
            (policy?['position_seconds'] as int?) ?? position.inSeconds;
        final changed =
            (policy?['changed'] as bool?) ??
            (posInSeconds != this.position.value);
        final updateStateAtZero =
            (policy?['update_state_at_zero'] as bool?) ??
            (changed && posInSeconds == 0 && playerStatus.isPlaying);
        if (changed) {
          if (updateStateAtZero) {
            _updatePlaybackState(position: position);
          }

          this.position.value = posInSeconds;

          makeHeartBeat(
            (policy?['heartbeat_seconds'] as int?) ?? posInSeconds,
          );
        }

        for (final element in _positionListeners) {
          element(position);
        }
      }),
      stream.duration.listen((Duration duration) {
        if (!isCurrent()) return;
        updateDuration(duration);
        _updateIOSPip();
      }),
      stream.buffer.listen((Duration buffer) {
        if (!isCurrent()) return;
        final seconds = buffer.inSeconds;
        if (buffered.value != seconds) {
          buffered.value = seconds;
        }
      }),
      stream.buffering.listen((bool buffering) {
        if (!isCurrent()) return;
        if (isBuffering.value == buffering) return;

        isBuffering.value = buffering;
        if (!playerStatus.isCompleted) {
          _stopWakeLockTimer();
          _updatePlaybackState();
        }
      }),
      if (kDebugMode)
        stream.log.listen(((PlayerLog log) {
          if (!isCurrent()) return;
          if (log.level == 'error' || log.level == 'fatal') {
            Utils.reportError(
              '${log.level}: ${log.prefix}: ${log.text}\n${player.state.playlist}',
              null,
            );
          } else {
            debugPrint(log.toString());
          }
        })),
      stream.error.listen((String event) {
        if (!isCurrent()) return;
        if (dataSource is FileSource &&
            event.startsWith("Failed to open file")) {
          return;
        }
        if (isLive) {
          final policy = _playerErrorPolicy(event);
          final shouldRefresh =
              policy?['refresh_live'] == true ||
              (policy == null &&
                  (event.startsWith('tcp: ffurl_read returned ') ||
                      event.startsWith("Failed to open https://") ||
                      event.startsWith("Can not open external file https://")));
          if (shouldRefresh) _scheduleRefresh();
          return;
        }
        if (_shouldTryProxy(event)) {
          unawaited(
            _retryWithProxy(
              generation: _playbackRequestGeneration,
            ).catchError((Object error) {
              if (kDebugMode) {
                debugPrint('plPlayer proxy retry failed: $error');
              }
            }),
          );
          return;
        }
        final policy = _playerErrorPolicy(event);
        final shouldRefresh =
            policy?['refresh'] == true ||
            (policy == null &&
                (event.startsWith("Failed to open https://") ||
                    event.startsWith("Can not open external file https://") ||
                    _isProxyOpenFailure(event) ||
                    event.startsWith('tcp: ffurl_read returned ')));
        if (shouldRefresh) {
          EasyThrottle.throttle(
            'controllerStream.error.listen',
            const Duration(milliseconds: 10000),
            _scheduleRefresh,
          );
        } else if (event.startsWith('Could not open codec')) {
          SmartDialog.showToast('无法加载解码器, $event，可能会切换至软解');
        } else if (!onlyPlayAudio.value) {
          if (event.startsWith("error running") ||
              event.startsWith("Failed to open .") ||
              event.startsWith("Cannot open") ||
              event.startsWith("Can not open")) {
            return;
          }
          if (!kDebugMode) {
            Utils.reportError('$event\n${player.state.playlist}');
          }
          // SmartDialog.showToast('视频加载错误, $event');
        }
      }),
    ];
  }

  /// 移除事件监听
  void _removeListeners() {
    _retryTimer?.cancel();
    _retryTimer = null;
    final subscriptions = _subscriptions;
    _subscriptions = null;
    if (subscriptions != null) {
      for (final subscription in subscriptions) {
        unawaited(
          subscription.cancel().catchError((
            Object error,
            StackTrace stackTrace,
          ) {
            if (kDebugMode) {
              debugPrint('player listener cleanup failed: $error');
            }
          }),
        );
      }
      subscriptions.clear();
    }
    _playbackRequest = null;
    _proxyFallback = false;
    _proxyFallbackPending = false;
  }

  /// 跳转至指定位置
  Future<void> seekTo(Duration position) async {
    if (_playerCount == 0) return;

    _heartDuration = position.inSeconds;
    RustHttpEngine.resetPlayerHeartbeat(_heartDuration);

    danmakuController?.clear();
    try {
      await _videoPlayerController?.seek(position);
      _updateIOSPip(position);
    } catch (e) {
      if (kDebugMode) debugPrint('seek failed: $e');
    }
  }

  /// 设置倍速
  Future<void> setPlaybackSpeed(double speed) async {
    lastPlaybackSpeed = playbackSpeed;

    final player = _videoPlayerController;
    if (player == null || speed == player.state.rate) return;

    try {
      await player.setRate(speed);
    } catch (error) {
      if (kDebugMode) debugPrint('setPlaybackSpeed failed: $error');
      return;
    }
    if (!isLive) {
      _playbackSpeed.value = speed;
      _applyPlaybackSpeedBuffer(speed);
    }
    _updatePlaybackState();
    if (danmakuController != null) {
      try {
        danmakuController?.updateOption(
          danmakuController!.option.copyWith(
            duration: DanmakuOptions.danmakuDuration / speed,
            staticDuration: DanmakuOptions.danmakuStaticDuration / speed,
          ),
        );
      } catch (_) {}
    }
  }

  void _applyPlaybackSpeedBuffer(double speed) {
    final player = _videoPlayerController;
    if (player == null) return;
    final options = Pref.initBuffer(
      playbackSpeed: speed,
      audioOnly: onlyPlayAudio.value,
    );
    for (final key in const ['cache-secs', 'demuxer-hysteresis-secs']) {
      final value = options[key];
      if (value == null) continue;
      try {
        player.setProperty(key, value);
      } on Object {
        // Some mpv builds reject changing cache options during playback.
      }
    }
  }

  /// 播放视频
  Future<void> play({bool repeat = false, bool hideControls = true}) async {
    if (_playerCount == 0) return;
    // 播放时自动隐藏控制条
    if (hideControls) controls = false;
    // repeat为true，将从头播放
    if (repeat) {
      await seekTo(Duration.zero);
    }

    try {
      await _videoPlayerController?.play();
    } catch (error) {
      if (kDebugMode) debugPrint('play failed: $error');
      return;
    }

    audioSessionHandler?.setActive(true);

    _transitionPlayerStatus('play');
  }

  /// 暂停播放
  Future<void> pause({
    bool notify = true,
    bool isInterrupt = false,
    bool fromLifecycle = false,
  }) async {
    if (!fromLifecycle) _pausedByLifecycle = false;
    try {
      await _videoPlayerController?.pause();
    } catch (error) {
      if (kDebugMode) debugPrint('pause failed: $error');
      return;
    }
    _transitionPlayerStatus('pause');

    // 主动暂停时让出音频焦点
    if (!isInterrupt) {
      audioSessionHandler?.setActive(false);
    }
  }

  bool tripling = false;

  /// 隐藏控制条
  void hideTaskControls() {
    _timer?.cancel();
    _timer = Timer(showControlDuration, () {
      if (!isSeeking.value && !tripling && hoverDx == null) {
        controls = false;
      }
      _timer = null;
    });
  }

  void onSeekStart(int seekFrom) {
    seekPosition.value = seekFrom;
    isSeeking.value = true;
  }

  void onSeekEnd() {
    hidePreviewIfNeeded();
    hasToasted = false;
    isSeeking.value = false;
    hideTaskControls();
  }

  final RxBool volumeIndicator = false.obs;
  Timer? volumeTimer;
  bool volumeInterceptEventStream = false;

  final double maxVolume = PlatformUtils.isDesktop ? Pref.maxVolume : 1.0;
  Future<void> setVolume(double volume, {bool showIndicator = true}) async {
    if (this.volume.value != volume) {
      this.volume.value = volume;
      try {
        if (PlatformUtils.isDesktop) {
          await setVolumeCapped(_videoPlayerController, volume);
        } else {
          FlutterVolumeController.updateShowSystemUI(false);
          await FlutterVolumeController.setVolume(volume);
        }
      } catch (err) {
        if (kDebugMode) debugPrint(err.toString());
      }
    }
    if (showIndicator) {
      volumeIndicator.value = true;
    }
    volumeInterceptEventStream = true;
    volumeTimer?.cancel();
    volumeTimer = Timer(const Duration(milliseconds: 200), () {
      volumeIndicator.value = false;
      volumeInterceptEventStream = false;
      if (PlatformUtils.isDesktop) {
        setting.put(SettingBoxKey.desktopVolume, volume.toPrecision(3));
      }
    });
  }

  /// Toggle Change the videofit accordingly
  void toggleVideoFit(VideoFitType value) {
    _prefFit = videoFit.value = value;
    video.put(VideoBoxKey.cacheVideoFit, value.index);
  }

  /// 读取fit
  var _prefFit = VideoFitType.values[Pref.cacheVideoFit];
  void _initVideoFit() {
    if (_prefFit == .fill && _isVertical) {
      videoFit.value = .contain;
    } else {
      videoFit.value = _prefFit;
    }
  }

  /// 设置后台播放
  void setBackgroundPlay(bool val) {
    videoPlayerServiceHandler?.enableBackgroundPlay = val;
    if (!tempPlayerConf) {
      setting.put(SettingBoxKey.enableBackgroundPlay, val);
    }
  }

  set controls(bool visible) {
    showControls.value = visible;
    _timer?.cancel();
    if (visible) {
      hideTaskControls();
    }
  }

  Timer? longPressTimer;
  void cancelLongPressTimer() {
    longPressTimer?.cancel();
    longPressTimer = null;
  }

  /// 设置长按倍速状态 live模式下禁用
  Future<void> setLongPressStatus(bool val) async {
    if (isLive) {
      return;
    }
    if (controlsLock.value) {
      return;
    }
    if (longPressStatus.value == val) {
      return;
    }
    if (val) {
      if (playerStatus.isPlaying) {
        longPressStatus.value = val;
        HapticFeedback.lightImpact();
        await setPlaybackSpeed(
          enableAutoLongPressSpeed ? playbackSpeed * 2 : longPressSpeed,
        );
      }
    } else {
      // if (kDebugMode) debugPrint('$playbackSpeed');
      longPressStatus.value = val;
      await setPlaybackSpeed(lastPlaybackSpeed);
    }
  }

  bool get isCompleted =>
      videoPlayerController!.state.completed ||
      durationInMilliseconds - positionInMilliseconds <= 50;

  // 双击播放、暂停
  Future<void> onDoubleTapCenter() async {
    final player = _videoPlayerController;
    if (player == null) return;
    try {
      if (!isLive && isCompleted) {
        await player.seek(Duration.zero);
        await player.play();
      } else if (player.state.playing) {
        await pause();
      } else {
        await play(hideControls: false);
      }
    } catch (error) {
      if (kDebugMode) debugPrint('toggle playback failed: $error');
    }
  }

  final RxBool mountSeekBackwardButton = false.obs;
  final RxBool mountSeekForwardButton = false.obs;

  void onDoubleTapSeekBackward() {
    mountSeekBackwardButton.value = true;
  }

  void onDoubleTapSeekForward() {
    mountSeekForwardButton.value = true;
  }

  void onForward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position + duration);
  }

  void onBackward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position - duration);
  }

  void multiBackwardStart([_]) {
    isSeeking.value = true;
    seekPosition.value = max(0, seekPosition.value - fastForBackwardInSeconds);
  }

  void multiBackwardEnd() {
    if (isSeeking.value) {
      isSeeking.value = false;
      onForwardBackward(Duration(seconds: seekPosition.value));
    } else {
      onBackward(fastForBackwardDuration);
    }
  }

  void onForwardBackward(Duration duration) {
    final player = _videoPlayerController;
    if (player == null) return;
    seekTo(
      duration.clamp(Duration.zero, player.state.duration),
    ).whenComplete(play);
  }

  void doubleTapFuc(DoubleTapType type) {
    if (!enableQuickDouble) {
      onDoubleTapCenter();
      return;
    }
    switch (type) {
      case DoubleTapType.left:
        // 双击左边区域 👈
        onDoubleTapSeekBackward();
        break;
      case DoubleTapType.center:
        onDoubleTapCenter();
        break;
      case DoubleTapType.right:
        // 双击右边区域 👈
        onDoubleTapSeekForward();
        break;
    }
  }

  /// 关闭控制栏
  void onLockControl(bool val) {
    feedBack();
    controlsLock.value = val;
    if (!val && showControls.value) {
      showControls.refresh();
    }
    controls = !val;
  }

  void _setFullScreen(bool val) {
    isFullScreen.value = val;
    updateSubtitleStyle();
  }

  double screenRatio = 0.0;
  bool isManualFS = true;
  late final FullScreenMode mode = Pref.fullScreenMode;
  late final horizontalScreen = Pref.horizontalScreen;
  late final removeSafeArea = Pref.removeSafeArea;

  Future<void>? changeOrientation({
    required bool isVertical,
    DeviceOrientation? orientation,
  }) {
    if (orientation == null && (mode == .none || mode == .gravity)) {
      return null;
    }
    if (orientation == null &&
        (mode == .vertical ||
            (mode == .auto && isVertical) ||
            (mode == .ratio && (isVertical || screenRatio < kScreenRatio)))) {
      return portraitUpMode();
    } else {
      // https://github.com/flutter/flutter/issues/73651
      // https://github.com/flutter/flutter/issues/183708
      if (Platform.isAndroid) {
        if ((orientation ?? _orientation) == .landscapeRight) {
          return landscapeRightMode();
        } else {
          return landscapeLeftMode();
        }
      } else {
        if (orientation == .landscapeLeft) {
          return landscapeLeftMode();
        } else {
          return landscapeRightMode();
        }
      }
    }
  }

  // 全屏
  bool _fsProcessing = false;
  Future<void> triggerFullScreen({
    bool status = true,
    bool inAppFullScreen = false,
    DeviceOrientation? orientation,
    bool isManualFS = true,
  }) async {
    if (isDesktopPip) return;
    if (isFullScreen.value == status) return;

    if (_fsProcessing) return;
    _fsProcessing = true;
    this.isManualFS = isManualFS;
    try {
      if (status) {
        if (PlatformUtils.isMobile) {
          hideSystemBar();
          await changeOrientation(
            isVertical: isVertical,
            orientation: orientation,
          );
        } else {
          enterDesktopFullScreen(inAppFullScreen: inAppFullScreen);
        }
      } else {
        if (PlatformUtils.isMobile) {
          if (!removeSafeArea) {
            showSystemBar();
          }
          if (orientation == null && mode == .none) {
            return;
          }
          await resetScreenRotation();
        } else {
          exitDesktopFullScreen();
        }
      }
    } finally {
      _setFullScreen(status);
      _fsProcessing = false;
    }
  }

  void addPositionListener(ValueChanged<Duration> listener) {
    if (_playerCount == 0) return;
    _positionListeners.add(listener);
  }

  void removePositionListener(ValueChanged<Duration> listener) =>
      _positionListeners.remove(listener);

  void addStatusLister(ValueChanged<PlayerStatus> listener) {
    if (_playerCount == 0) return;
    _statusListeners.add(listener);
  }

  void removeStatusLister(ValueChanged<PlayerStatus> listener) =>
      _statusListeners.remove(listener);

  // 记录播放记录
  Future<void>? makeHeartBeat(
    int progress, {
    HeartBeatType type = .playing,
    bool isManual = false,
    dynamic aid,
    dynamic bvid,
    dynamic cid,
    dynamic epid,
    dynamic seasonId,
    dynamic pgcType,
    VideoType? videoType,
  }) {
    final event = switch (type) {
      .playing => 'playing',
      .status => 'status',
      .completed => 'completed',
    };
    final nearEnd = (durationInMilliseconds - positionInMilliseconds) <= 1000;
    final policy = RustHttpEngine.processPlayerHeartbeat(
      progress: progress,
      event: event,
      isLive: isLive,
      enabled: enableHeart,
      isPaused: playerStatus.isPaused,
      isManual: isManual,
      isCompleted: playerStatus.isCompleted,
      nearEnd: nearEnd,
    );
    if (policy != null) {
      if (policy['should_send'] != true) return null;
      _heartDuration = (policy['next_progress'] as int?) ?? _heartDuration;
      progress = (policy['report_progress'] as int?) ?? progress;
    } else {
      if (isLive ||
          !enableHeart ||
          progress == 0 ||
          (playerStatus.isPaused && !isManual)) {
        return null;
      }
      switch (type) {
        case .playing:
          if (progress - _heartDuration >= 5) {
            _heartDuration = progress;
          } else {
            return null;
          }
        case .status:
          if (progress - _heartDuration >= 2) {
            _heartDuration = progress;
          } else {
            return null;
          }
        case .completed:
          if (playerStatus.isCompleted && nearEnd) {
            progress = -1;
          }
      }
    }

    return VideoHttp.heartBeat(
      aid: aid ?? _aid,
      bvid: bvid ?? _bvid,
      cid: cid ?? this.cid,
      progress: progress,
      epid: epid ?? _epid,
      seasonId: seasonId ?? _seasonId,
      subType: pgcType ?? _pgcType,
      videoType: videoType ?? _videoType,
    );
  }

  /// Rust-owned end-of-item policy; the page still selects the next queue item.
  String get queueCompletionAction =>
      RustHttpEngine.processPlayerQueueCompletion(playRepeat.index) ??
      switch (playRepeat) {
        .pause => 'pause',
        .singleCycle => 'replay',
        .listOrder => 'stop',
        .listCycle => 'wrap',
        .autoPlayRelated => 'related',
      };

  void setPlayRepeat(PlayRepeat type) {
    playRepeat = type;
    if (!tempPlayerConf) video.put(VideoBoxKey.playRepeat, type.index);
  }

  void putSubtitleSettings() {
    setting.putAllNE({
      SettingBoxKey.subtitleFontScale: subtitleFontScale,
      SettingBoxKey.subtitleFontScaleFS: subtitleFontScaleFS,
      SettingBoxKey.subtitlePaddingH: subtitlePaddingH,
      SettingBoxKey.subtitlePaddingB: subtitlePaddingB,
      SettingBoxKey.subtitleBgOpacity: subtitleBgOpacity,
      SettingBoxKey.subtitleStrokeWidth: subtitleStrokeWidth,
      SettingBoxKey.subtitleFontWeight: subtitleFontWeight,
    });
  }

  bool _isCloseAll = false;
  bool get isCloseAll => _isCloseAll;

  Future<void>? resetScreenRotation() {
    if (horizontalScreen) {
      return fullMode();
    } else {
      return portraitUpMode();
    }
  }

  void onCloseAll() {
    _isCloseAll = true;
    if (PlatformUtils.isDesktop) exitDesktopFullScreen();
    dispose();
    Get.until((route) => route.isFirst);
  }

  void dispose() {
    if (_lifecycle != _PlayerControllerLifecycle.active) return;
    // 每次减1，最后销毁
    resetScreenRotation();
    cancelLongPressTimer();
    final lifecycle = RustHttpEngine.processPlayerLifecycle(
      event: 'release',
      forceClose: _isCloseAll,
    );
    if (lifecycle != null) {
      _playerCount = (lifecycle['player_count'] as int?) ?? 0;
      if (lifecycle['should_dispose'] != true) {
        _heartDuration = 0;
        return;
      }
    } else if (!_isCloseAll && _playerCount > 1) {
      _playerCount -= 1;
      _heartDuration = 0;
      return;
    }

    _lifecycle = _PlayerControllerLifecycle.disposing;
    WidgetsBinding.instance.removeObserver(this);
    isInBackground.value = false;
    _pausedByLifecycle = false;
    _lifecycleGeneration++;
    _sourceGeneration++;
    _processing = false;
    _playerCount = 0;
    if (removeSafeArea) {
      showSystemBar();
    }
    danmakuController = null;
    _stopOrientationListener();
    _disableAutoEnterPip();
    setPlayCallBack(null);
    dmState.clear();
    _clearPreview();
    if (Platform.isAndroid) {
      AndroidHelper$ToDart.onUserLeaveHint = null;
    } else if (Platform.isIOS) {
      IOSPipHelper.dispose();
    }
    _timer?.cancel();
    _timer = null;
    volumeTimer?.cancel();
    volumeTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _stopWakeLockTimer();
    cancelLongPressTimer();
    volumeIndicator.value = false;
    volumeInterceptEventStream = false;
    // _position.close();
    // _playerEventSubs?.cancel();
    // _sliderPosition.close();
    // _sliderTempPosition.close();
    // _isSliderMoving.close();
    // _duration.close();
    // _buffered.close();
    // _showControls.close();
    // _controlsLock.close();

    // playerStatus.close();
    // dataStatus.close();

    if (PlatformUtils.isDesktop && isAlwaysOnTop.value) {
      WindowController.instance.window?.isAlwaysOnTop = false;
    }

    _removeListeners();
    unbindAudioEffect();
    _positionListeners.clear();
    _statusListeners.clear();
    unawaited(WakelockPlus.disable());
    if (kDebugMode) {
      debugPrint('dispose player');
    }
    final player = _videoPlayerController;
    final pendingSourceLoads = _sourceLoadQueue;
    _videoPlayerController = null;
    _videoController = null;
    _playbackRequest = null;
    _playbackRequestGeneration = -1;
    _sourceLoadQueue = Future<void>.value();
    _lifecycle = _PlayerControllerLifecycle.disposed;
    if (identical(_instance, this)) _instance = null;
    // Keep the media session metadata alive when the native player is
    // intentionally continuing in the background. Otherwise clear stale
    // notification/session state as part of the final player teardown.
    final keepBackgroundPlayback =
        continuePlayInBackground.value && player?.state.playing == true;
    if (!keepBackgroundPlayback) {
      videoPlayerServiceHandler?.clear();
    }

    // Release the native player only after an in-flight open/replace operation
    // has observed the invalidated lifecycle generation and settled.
    if (player != null) {
      _nativeDisposeFuture = _disposePlayerAfterPendingLoads(
        player,
        pendingSourceLoads,
      );
      unawaited(_nativeDisposeFuture);
    } else {
      _nativeDisposeFuture = Future<void>.value();
    }
    if (!continuePlayInBackground.value || player?.state.playing != true) {
      final deactivate = audioSessionHandler?.setActive(false);
      if (deactivate != null) unawaited(deactivate);
    }
  }

  Future<void> _disposePlayerAfterPendingLoads(
    Player player,
    Future<void> pendingSourceLoads,
  ) async {
    try {
      await pendingSourceLoads;
    } catch (_) {
      // A failed source open must not prevent native resource cleanup.
    }
    try {
      await player.dispose();
    } catch (error) {
      if (kDebugMode) debugPrint('dispose player failed: $error');
    }
  }

  static void updatePlayCount() {
    _instance?.dispose();
  }

  void setContinuePlayInBackground() {
    continuePlayInBackground.toggle();
    if (!tempPlayerConf) {
      setting.put(
        SettingBoxKey.continuePlayInBackground,
        continuePlayInBackground.value,
      );
    }
  }

  late final Map<String, ui.Image?> previewCache = {};
  LoadingState<VideoShotData>? videoShot;
  double? hoverDx;
  late final RxBool showPreview = false.obs;
  late final showSeekPreview = Pref.showSeekPreview;
  late final previewIndex = RxnInt();

  void updatePreviewIndex(int seconds) {
    if (videoShot == null) {
      videoShot = LoadingState.loading();
      getVideoShot();
      return;
    }
    if (videoShot case Success(:final response)) {
      showPreview.value = true;
      final index = max(
        0,
        (response.index.where((item) => item <= seconds).length - 2),
      );
      if (previewIndex.value != index) {
        previewIndex.value = index;
      } else if (hoverDx != null) {
        previewIndex.refresh();
      }
    }
  }

  void hidePreviewIfNeeded() {
    if (showSeekPreview) {
      hidePreview();
    }
  }

  void hidePreview() {
    hoverDx = null;
    showPreview.value = false;
  }

  void _clearPreview() {
    hidePreview();
    previewIndex.value = null;
    videoShot = null;
    for (final i in previewCache.values) {
      i?.dispose();
    }
    previewCache.clear();
  }

  Future<void> getVideoShot() async {
    videoShot = await VideoHttp.videoshot(bvid: bvid, cid: cid!);
  }

  int _screenshotState = 0;
  Future<void> takeScreenshot() async {
    if (_screenshotState > 0) return;
    _screenshotState = 1;
    SmartDialog.showToast('截图中');
    final image = await videoPlayerController?.screenshot();
    if (image != null) {
      SmartDialog.showToast('点击弹窗或按 Enter 保存截图');
      await showDialog(
        context: Get.context!,
        requestFocus: true,
        builder: (context) {
          Future<void> save() async {
            if (_screenshotState > 1) return;
            _screenshotState = 2;
            final bytes = await image.toByteData(format: .png);
            if (bytes != null) {
              final time = DurationUtils.formatDuration(
                positionInMilliseconds / 1000,
              ).replaceAll(':', '-');
              ImageUtils.saveByteImg(
                bytes: bytes.buffer.asUint8List(),
                fileName: 'screenshot_${cid}_$time',
              );
            } else {
              SmartDialog.showToast('保存失败');
            }
            Get.back();
          }

          return Focus(
            autofocus: true,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent) {
                final key = event.logicalKey;
                if (key == .keyS || key == .enter || key == .numpadEnter) {
                  save();
                  return .handled;
                }
              }
              return .ignored;
            },
            child: GestureDetector(
              onTap: save,
              child: Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: min(MediaQuery.widthOf(context) / 3, 350),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          width: 5,
                          color: ColorScheme.of(context).surface,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: RawImage(image: image),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
      image.dispose();
    } else {
      SmartDialog.showToast('截图失败');
    }
    _screenshotState = 0;
  }

  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (didPop) {
      if (playerStatus.isPlaying) {
        pause();
      }

      setPlayCallBack(null);

      if (Platform.isAndroid && _playerCount <= 1) {
        _disableAutoEnterPip();
        if (!setSystemBrightness) {
          ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
        }
      }

      return;
    }

    if (controlsLock.value) {
      onLockControl(false);
      return;
    }
    if (isDesktopPip) {
      exitDesktopPip();
      return;
    }
    if (isFullScreen.value) {
      triggerFullScreen(status: false);
      return;
    }
    Get.back();
  }
}

class _PlaybackRequest {
  const _PlaybackRequest({
    required this.dataSource,
    required this.extras,
    required this.seekTo,
    required this.onlyPlayAudio,
    required this.isLive,
    required this.isFileSource,
  });

  final DataSource dataSource;
  final Map<String, String> extras;
  final Duration? seekTo;
  final bool onlyPlayAudio;
  final bool isLive;
  final bool isFileSource;
}
