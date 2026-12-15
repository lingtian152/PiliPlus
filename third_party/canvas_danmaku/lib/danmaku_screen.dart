import 'dart:math';

import 'package:canvas_danmaku/danmaku_controller.dart';
import 'package:canvas_danmaku/danmaku_manager.dart';
import 'package:canvas_danmaku/models/danmaku_content_item.dart';
import 'package:canvas_danmaku/models/danmaku_item.dart';
import 'package:canvas_danmaku/models/danmaku_option.dart';
import 'package:canvas_danmaku/scroll_danmaku_painter.dart';
import 'package:canvas_danmaku/special_danmaku_painter.dart';
import 'package:canvas_danmaku/static_danmaku_painter.dart';
import 'package:canvas_danmaku/utils/utils.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

class DanmakuScreen<T> extends StatefulWidget {
  /// Optional native layout backend. Returns the track index for a new scroll
  /// danmaku, or null/-1 when the Dart fallback should be used.
  static int? Function(
    List<({double x, double width})?> tracks,
    double viewWidth,
    double newWidth,
    bool fixedVelocity,
  )? nativeTrackSelector;

  // 创建Screen后返回控制器
  final ValueChanged<DanmakuController<T>> createdController;
  final DanmakuOption option;
  final Size size;

  const DanmakuScreen({
    super.key,
    required this.createdController,
    required this.option,
    required this.size,
  });

  @override
  State<DanmakuScreen<T>> createState() => _DanmakuScreenState<T>();
}

class _DanmakuScreenState<T> extends State<DanmakuScreen<T>>
    with SingleTickerProviderStateMixin {
  /// 视图宽度
  double _viewWidth = 0;
  double _viewHeight = 0;
  double devicePixelRatio = 1;

  /// 弹幕配置
  late DanmakuOption _option;

  late final _danmakuManager = DanmakuManager<T>();
  List<List<DanmakuItem<T>>> get _scrollDanmakuItems =>
      _danmakuManager.scrollDanmaku;
  int get _scrollDanmakuCount => _danmakuManager.scrollCount;
  ValueNotifier<List<DanmakuItem<T>?>> get _staticDanmakuItems =>
      _danmakuManager.staticDanmaku;
  List<DanmakuItem<T>> get _specialDanmakuItems =>
      _danmakuManager.specialDanmaku;
  int get _trackCount => _danmakuManager.trackCount;
  late final _specialNotifier = ValueNotifier(0);

  bool get _isEmpty => _danmakuManager.isEmpty;

  /// 弹幕高度
  double _danmakuHeight = 0;

  /// 滚动弹幕速度或时间，负号表示速度
  double _scrollVelocityOrDuration = 0;

  late final _random = Random();

  late final Ticker _ticker;
  late final ValueNotifier<int> _scrollNotifier;
  int _currentTick = 0;
  late int _lastTick = 0;

  /// 运行状态
  bool _running = true;

  @override
  void initState() {
    super.initState();
    _option = widget.option;
    if (!_option.scrollFixedVelocity) {
      _scrollVelocityOrDuration = _option.durationInMilliseconds;
    }
    DmUtils.updateSelfSendPaint(_option.strokeWidth);

    _danmakuHeight = _textPainter.height;

    _ticker = createTicker(_tick);
    _scrollNotifier = ValueNotifier(0);

    widget.createdController(DanmakuController<T>(
      addDanmaku: _addDanmaku,
      updateOption: _updateOption,
      pause: _pause,
      resume: _resume,
      clear: _clear,
      getOption: () => _option,
      isRunning: () => _running,
      manager: _danmakuManager,
      getTrackHeight: () => _danmakuHeight,
    ));

    _init(widget.size);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    DmUtils.fontFamily = DefaultTextStyle.of(context).style.fontFamily;

    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    DmUtils.devicePixelRatio = devicePixelRatio;
    if (devicePixelRatio > this.devicePixelRatio) {
      _danmakuManager.invalidateImages();
      this.devicePixelRatio = devicePixelRatio;
    }
  }

  int _time = 0;
  void _tick(Duration elapsed) {
    final tick = elapsed.inMilliseconds + _lastTick;
    _currentTick = tick;
    if (_scrollDanmakuCount > 0) {
      _scrollNotifier.value = tick;
    }
    if (_specialDanmakuItems.isNotEmpty) {
      _specialNotifier.value = tick;
    }
    if (_time++ > 10) {
      _time = 0;
      _lazyTick(_currentTick);
    }
  }

  TextPainter get _textPainter => TextPainter(
        text: TextSpan(
          text: '弹幕',
          style: TextStyle(
            fontSize: _option.fontSize,
            height: _option.lineHeight,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  void dispose() {
    _running = false;
    _ticker.dispose();
    _scrollNotifier.dispose();
    _specialNotifier.dispose();
    _danmakuManager.dispose();
    super.dispose();
  }

  bool _handleNormalDanmaku(
    DanmakuContentItem<T> content,
    bool Function(int, double) canAdd, {
    bool scroll = false,
  }) {
    bool added = false;

    final paragraph = DmUtils.generateParagraph(
      content: content,
      fontSize: _option.fontSize,
      fontWeight: _option.fontWeight,
    );

    final danmakuWidth = (content.selfSend
            ? paragraph.maxIntrinsicWidth + 4
            : paragraph.maxIntrinsicWidth) +
        _option.strokeWidth;
    final danmakuHeight = paragraph.height + _option.strokeWidth;

    if (!scroll &&
        content.type != DanmakuItemType.scroll &&
        _option.static2Scroll &&
        danmakuWidth > _viewWidth) {
      paragraph.dispose();
      return false;
    }

    DanmakuItem<T> getItem() => DanmakuItem<T>(
        xPosition: _viewWidth,
        width: danmakuWidth,
        height: danmakuHeight,
        content: content,
        image: DmUtils.recordDanmakuImage(
          contentParagraph: paragraph,
          content: content,
          fontSize: _option.fontSize,
          fontWeight: _option.fontWeight,
          strokeWidth: _option.strokeWidth,
        ));

    final rustIndex = (content.type == DanmakuItemType.scroll || scroll)
        ? DanmakuScreen.nativeTrackSelector?.call(
            _scrollDanmakuItems.map((list) {
              final item = list.lastOrNull;
              return item == null
                  ? null
                  : (x: item.xPosition, width: item.width);
            }).toList(growable: false),
            _viewWidth,
            danmakuWidth,
            _option.scrollFixedVelocity,
          )
        : null;

    if (rustIndex != null && rustIndex >= 0 && rustIndex < _trackCount) {
      _addScrollDanmaku(rustIndex, getItem());
      added = true;
    } else {
      for (var i = 0; i < _trackCount; i++) {
        final index =
            content.type == DanmakuItemType.bottom ? _trackCount - 1 - i : i;

        if (added = canAdd(index, danmakuWidth)) {
          final item = getItem();
          if (content.type == DanmakuItemType.scroll || scroll) {
            _addScrollDanmaku(index, item);
          } else {
            _danmakuManager.addStatic(index, item);
            if (_running) {
              _staticDanmakuItems.refresh();
            }
          }
          break;
        }
      }
    }
    if (added) {
      if (_running && !_ticker.isActive) {
        _ticker.start();
      }
    } else {
      if (content.selfSend) {
        _addScrollDanmaku(0, getItem());
        added = true;
      } else if ((content.type == DanmakuItemType.scroll || scroll) &&
          _option.massiveMode) {
        _addScrollDanmaku(_random.nextInt(_trackCount), getItem());
        added = true;
      }
    }

    paragraph.dispose();
    return added;
  }

  /// 添加弹幕
  bool _addDanmaku(DanmakuContentItem<T> content) {
    if (!mounted) {
      return false;
    }

    bool added;
    switch (content.type) {
      case DanmakuItemType.scroll:
        if (_option.hideScroll) return false;
        added = _handleNormalDanmaku(content, _scrollCanAddToTrack);
        break;
      case DanmakuItemType.top:
      case DanmakuItemType.bottom:
        if (_option.hideWhat(content.type)) return false;
        added = _handleNormalDanmaku(content, _staticCanAddToTrack);
        if (!added && _option.static2Scroll && !_option.hideScroll) {
          added =
              _handleNormalDanmaku(content, _scrollCanAddToTrack, scroll: true);
        }
        break;
      case DanmakuItemType.special:
        if (_option.hideSpecial) return false;
        added = true;
        _danmakuManager.addSpecial(
          DanmakuItem<T>(
              width: 0,
              height: 0,
              content: content,
              image: DmUtils.recordSpecialDanmakuImg(
                content: content as SpecialDanmakuContentItem,
                fontWeight: _option.fontWeight,
                strokeWidth: _option.strokeWidth,
              )),
        );
        _refreshSpecialPainter();
        if (_running && !_ticker.isActive) {
          _ticker.start();
        }
        break;
    }
    return added;
  }

  void _addScrollDanmaku(int track, DanmakuItem<T> item) {
    final wasEmpty = _scrollDanmakuCount == 0;
    _danmakuManager.addScroll(track, item);
    if (wasEmpty) {
      final tick = _currentTick;
      if (_scrollNotifier.value == tick) {
        _scrollNotifier.refresh();
      } else {
        _scrollNotifier.value = tick;
      }
    }
  }

  void _refreshSpecialPainter() {
    final tick = _currentTick;
    if (_specialNotifier.value == tick) {
      _specialNotifier.refresh();
    } else {
      _specialNotifier.value = tick;
    }
  }

  /// 暂停
  void _pause() {
    if (!mounted) return;
    _running = false;
    if (_ticker.isActive) {
      _lastTick = _currentTick;
      _ticker.stop();
    }
  }

  /// 恢复
  void _resume() {
    if (!mounted) return;
    _running = true;
    if (!_isEmpty && !_ticker.isActive) {
      _ticker.start();
    }
    _staticDanmakuItems.refresh();
  }

  /// 清空弹幕
  void _clear() {
    if (!mounted) return;
    _clearDanmakus();
  }

  /// 更新弹幕设置
  void _updateOption(DanmakuOption option) {
    if (option.durationInMilliseconds != _option.durationInMilliseconds ||
        option.scrollFixedVelocity != _option.scrollFixedVelocity) {
      _scrollVelocityOrDuration = option.scrollFixedVelocity
          ? -_viewWidth / option.durationInMilliseconds
          : option.durationInMilliseconds;
    }

    final lineHeightChanged = option.lineHeight != _option.lineHeight;
    if (lineHeightChanged) {
      _option = option;
      _danmakuHeight = _textPainter.height;
      _calcTracks();
      return;
    }

    final fontSizeChanged = option.fontSize != _option.fontSize;

    final clearScroll = option.hideScroll && !_option.hideScroll;

    final clearParagraph = fontSizeChanged ||
        option.fontWeight != _option.fontWeight ||
        option.strokeWidth != _option.strokeWidth;

    final needRestart = _ticker.isActive && clearScroll && clearParagraph;
    if (needRestart) {
      _lastTick = _currentTick;
      _ticker.stop();
    }

    /// 需要隐藏弹幕时清理已有弹幕
    if (clearScroll) {
      _danmakuManager.clearScroll();
      _scrollNotifier.refresh();
    }

    final clearTop = option.hideTop && !_option.hideTop;
    final clearBottom = option.hideBottom && !_option.hideBottom;
    if (clearTop || clearBottom) {
      _danmakuManager.clearStaticWhere((e) =>
            (clearTop && e.content.type == DanmakuItemType.top) ||
            (clearBottom && e.content.type == DanmakuItemType.bottom));
    }
    if (option.hideSpecial && !_option.hideSpecial) {
      _danmakuManager.clearSpecial();
      _refreshSpecialPainter();
    }

    /// 清理已经存在的 Paragraph 缓存
    if (clearParagraph) {
      DmUtils.updateSelfSendPaint(_option.strokeWidth);
      _danmakuManager.invalidateImages();
    }

    final areaChanged = option.area != _option.area;
    final safeAreaChanged = option.safeArea != _option.safeArea;
    _option = option;
    if (fontSizeChanged) {
      _danmakuHeight = _textPainter.height;
    }
    if (fontSizeChanged || areaChanged || safeAreaChanged) {
      _calcTracks();
    }

    if (needRestart) {
      _ticker.start();
    } else {
      _scrollNotifier.refresh();
      _staticDanmakuItems.refresh();
      if (_specialDanmakuItems.isNotEmpty) {
        _refreshSpecialPainter();
      }
    }
  }

  void _clearDanmakus() {
    final hadSpecialDanmaku = _specialDanmakuItems.isNotEmpty;
    _danmakuManager.clear();
    _scrollNotifier.refresh();
    if (hadSpecialDanmaku) {
      _refreshSpecialPainter();
    }
  }

  /// 确定滚动弹幕是否可以添加
  bool _scrollCanAddToTrack(int index, double newDanmakuWidth) {
    final item = _scrollDanmakuItems[index].lastOrNull;
    if (item == null) return true;
    // 首先保证进入屏幕时不发生重叠
    final right = item.xPosition + item.width;
    if (_viewWidth < right) {
      return false;
    }
    // 其次保证知道移出屏幕前不与速度慢的弹幕(弹幕宽度较小)发生重叠
    if (!_option.scrollFixedVelocity && item.width < newDanmakuWidth) {
      // (1 - ((_viewWidth - item.xPosition) / (item.width + _viewWidth))) > ((_viewWidth) / (_viewWidth + newDanmakuWidth))
      if (right * newDanmakuWidth >
          _viewWidth * (_viewWidth - item.xPosition)) {
        return false;
      }
    }
    return true;
  }

  /// 确定静态弹幕是否可以添加
  bool _staticCanAddToTrack(int index, double _) {
    return _staticDanmakuItems.value[index] == null;
  }

  @pragma("vm:prefer-inline")
  void _lazyTick(int tick) {
    final changes = _danmakuManager.removeExpired(
      tick: tick,
      scrollDuration: _option.durationInMilliseconds,
      staticDuration: _option.staticDurationInMilliseconds,
    );
    if (changes.scrollBecameEmpty) {
      _scrollNotifier.refresh();
    }
    if (changes.specialChanged) {
      _refreshSpecialPainter();
    }
    // 暂停动画
    if (_isEmpty && _ticker.isActive) {
      _lastTick = tick;
      _ticker.stop();
    }
  }

  void _calcTracks() {
    if (!_danmakuHeight.isFinite || _danmakuHeight <= 0) {
      if (_trackCount != 0) {
        _danmakuManager.resizeTracks(0);
        _scrollNotifier.refresh();
      }
      return;
    }

    final area = _viewHeight * _option.area;
    int newTrackCount = area.isFinite && area > 0
        ? (area / _danmakuHeight).floor()
        : 0;

    /// 为字幕留出余量
    if (_option.safeArea && _option.area == 1.0) {
      newTrackCount--;
    }
    newTrackCount = newTrackCount < 0 ? 0 : newTrackCount;
    if (newTrackCount != _trackCount) {
      _danmakuManager.resizeTracks(newTrackCount);
      _scrollNotifier.refresh();
    }
  }

  @override
  void didUpdateWidget(DanmakuScreen<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.size != widget.size) {
      _init(widget.size);
    }
  }

  void _init(Size size) {
    final viewWidth = size.width;
    final viewHeight = size.height;
    if (_viewWidth != viewWidth) {
      _viewWidth = viewWidth;
      if (_option.scrollFixedVelocity) {
        _scrollVelocityOrDuration =
            -_viewWidth / _option.durationInMilliseconds;
      }
    }
    if (_viewHeight != viewHeight) {
      _viewHeight = viewHeight;
      _calcTracks();
    }
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          RepaintBoundary.wrap(
            ValueListenableBuilder(
              valueListenable: _scrollNotifier,
              builder: (context, value, child) {
                return CustomPaint(
                  willChange: _running,
                  painter: ScrollDanmakuPainter(
                    length: _scrollDanmakuCount,
                    trackHeight: _danmakuHeight,
                    danmakuItems: _scrollDanmakuItems,
                    durationInMilliseconds: _scrollVelocityOrDuration,
                    fontSize: _option.fontSize,
                    fontWeight: _option.fontWeight,
                    strokeWidth: _option.strokeWidth,
                    running: _running,
                    tick: value,
                  ),
                  size: widget.size,
                );
              },
            ),
            0,
          ),
          RepaintBoundary.wrap(
            ValueListenableBuilder(
              valueListenable: _staticDanmakuItems,
              builder: (context, value, child) {
                return CustomPaint(
                  painter: StaticDanmakuPainter(
                    count: value.nonNulls.length,
                    trackHeight: _danmakuHeight,
                    danmakuItems: value,
                    staticDurationInMilliseconds:
                        _option.staticDurationInMilliseconds,
                    fontSize: _option.fontSize,
                    fontWeight: _option.fontWeight,
                    strokeWidth: _option.strokeWidth,
                    tick: _currentTick,
                  ),
                  size: widget.size,
                );
              },
            ),
            1,
          ),
          RepaintBoundary.wrap(
            ValueListenableBuilder(
              valueListenable: _specialNotifier,
              builder: (context, value, child) {
                if (_specialDanmakuItems.isEmpty) {
                  return const SizedBox.shrink();
                }
                return CustomPaint(
                  willChange: _running,
                  painter: SpecialDanmakuPainter(
                    length: _specialDanmakuItems.length,
                    danmakuItems: _specialDanmakuItems,
                    fontSize: _option.fontSize,
                    fontWeight: _option.fontWeight,
                    strokeWidth: _option.strokeWidth,
                    running: _running,
                    tick: value,
                  ),
                  size: widget.size,
                );
              },
            ),
            2,
          ),
        ],
      ),
    );
  }

}

extension ValueNotifierExt<T> on ValueNotifier<T> {
  @pragma("vm:prefer-inline")
  void refresh() {
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    notifyListeners();
  }
}
