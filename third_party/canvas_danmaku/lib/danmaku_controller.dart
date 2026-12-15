import 'package:canvas_danmaku/danmaku_manager.dart';
import 'package:canvas_danmaku/models/danmaku_content_item.dart';
import 'package:canvas_danmaku/models/danmaku_item.dart';
import 'package:canvas_danmaku/models/danmaku_option.dart';
import 'package:material_ui/material_ui.dart';

class DanmakuController<T> {
  final bool Function(DanmakuContentItem<T>) addDanmaku;
  final ValueChanged<DanmakuOption> updateOption;
  final VoidCallback pause;
  final VoidCallback resume;
  final VoidCallback clear;
  final ValueGetter<DanmakuOption> getOption;
  final ValueGetter<bool> isRunning;
  final DanmakuManager<T> manager;
  final ValueGetter<double> getTrackHeight;

  Iterable<(double, DanmakuItem<T>)> findDanmaku(Offset position) =>
      manager.findDanmaku(position, getTrackHeight());

  (double, DanmakuItem<T>)? findSingleDanmaku(Offset position) =>
      manager.findSingleDanmaku(position, getTrackHeight());

  List<List<DanmakuItem<T>>> get scrollDanmaku => manager.scrollDanmaku;
  List<DanmakuItem<T>?> get staticDanmaku => manager.staticDanmaku.value;
  List<DanmakuItem<T>> get specialDanmaku => manager.specialDanmaku;

  DanmakuOption get option => getOption();

  bool get running => isRunning();

  int get trackCount => manager.trackCount;

  DanmakuController({
    required this.addDanmaku,
    required this.updateOption,
    required this.pause,
    required this.resume,
    required this.clear,
    required this.getOption,
    required this.isRunning,
    required this.manager,
    required this.getTrackHeight,
  });
}
