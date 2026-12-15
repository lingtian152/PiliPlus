import 'dart:ui' show Offset;

import 'package:canvas_danmaku/models/danmaku_content_item.dart';
import 'package:canvas_danmaku/models/danmaku_item.dart';
import 'package:material_ui/material_ui.dart';

/// Owns danmaku track state and item lifetimes independently of painting.
class DanmakuManager<T> {
  final scrollDanmaku = <List<DanmakuItem<T>>>[];
  final staticDanmaku = ValueNotifier<List<DanmakuItem<T>?>>([]);
  final specialDanmaku = <DanmakuItem<T>>[];

  int trackCount = 0;
  int scrollCount = 0;
  int _staticCount = 0;

  bool get isEmpty =>
      scrollCount == 0 && _staticCount == 0 && specialDanmaku.isEmpty;

  void addScroll(int track, DanmakuItem<T> item) {
    scrollDanmaku[track].add(item);
    scrollCount++;
  }

  void addStatic(int track, DanmakuItem<T> item) {
    final previous = staticDanmaku.value[track];
    if (previous == null) {
      _staticCount++;
    } else {
      previous.dispose();
    }
    staticDanmaku.value[track] = item;
  }

  void addSpecial(DanmakuItem<T> item) => specialDanmaku.add(item);

  void clearScroll() {
    for (final track in scrollDanmaku) {
      for (final item in track) {
        item.dispose();
      }
      track.clear();
    }
    scrollCount = 0;
  }

  bool clearSpecial() {
    final hadItems = specialDanmaku.isNotEmpty;
    for (final item in specialDanmaku) {
      item.dispose();
    }
    specialDanmaku.clear();
    return hadItems;
  }

  void clearStaticWhere(bool Function(DanmakuItem<T>) shouldRemove) {
    var changed = false;
    for (var i = 0; i < staticDanmaku.value.length; i++) {
      final item = staticDanmaku.value[i];
      if (item != null && shouldRemove(item)) {
        item.dispose();
        staticDanmaku.value[i] = null;
        _staticCount--;
        changed = true;
      }
    }
    if (changed) _refreshStaticDanmaku();
  }

  void clear() {
    clearScroll();
    clearStaticWhere((_) => true);
    clearSpecial();
  }

  void dispose() {
    clear();
    staticDanmaku.dispose();
  }

  void invalidateImages() {
    for (final track in scrollDanmaku) {
      for (final item in track) {
        item.dispose();
      }
    }
    for (final item in staticDanmaku.value) {
      item?.dispose();
    }
    for (final item in specialDanmaku) {
      item.dispose();
    }
  }

  /// Updates active items and returns whether an empty layer needs repainting.
  ({bool scrollBecameEmpty, bool specialChanged}) removeExpired({
    required int tick,
    required double scrollDuration,
    required double staticDuration,
  }) {
    final oldScrollCount = scrollCount;
    for (final track in scrollDanmaku) {
      final oldLength = track.length;
      track.removeWhereUnsafe((item) => item.needRemove(
            item.expired ||
                (!item.suspend &&
                    item.drawTick != null &&
                    tick - item.drawTick! >= scrollDuration),
          ));
      scrollCount -= oldLength - track.length;
    }

    var staticChanged = false;
    for (var i = 0; i < staticDanmaku.value.length; i++) {
      final item = staticDanmaku.value[i];
      if (item != null &&
          item.needRemove(!item.suspend &&
              item.drawTick != null &&
              tick - item.drawTick! >= staticDuration)) {
        staticDanmaku.value[i] = null;
        _staticCount--;
        staticChanged = true;
      }
    }
    if (staticChanged) _refreshStaticDanmaku();

    final oldSpecialCount = specialDanmaku.length;
    specialDanmaku.removeWhereUnsafe((item) => item.needRemove(
          item.expired ||
              (item.drawTick != null &&
                  tick - item.drawTick! >=
                      (item.content as SpecialDanmakuContentItem).duration),
        ));

    return (
      scrollBecameEmpty: oldScrollCount > 0 && scrollCount == 0,
      specialChanged: oldSpecialCount != specialDanmaku.length,
    );
  }

  void resizeTracks(int count) {
    count = count < 0 ? 0 : count;
    if (count < trackCount) {
      for (var i = count; i < trackCount; i++) {
        final removedScroll = scrollDanmaku[i];
        scrollCount -= removedScroll.length;
        for (final item in removedScroll) {
          item.dispose();
        }
        final removedStatic = staticDanmaku.value[i];
        if (removedStatic != null) {
          removedStatic.dispose();
          _staticCount--;
        }
      }
    }

    staticDanmaku.value.length = count;
    scrollDanmaku.changeLength(count);
    trackCount = count;
    _refreshStaticDanmaku();
  }

  Iterable<(double, DanmakuItem<T>)> findDanmaku(
    Offset position,
    double trackHeight,
  ) sync* {
    if (!trackHeight.isFinite ||
        trackHeight <= 0 ||
        !position.dx.isFinite ||
        !position.dy.isFinite ||
        position.dy < 0) {
      return;
    }
    final index = position.dy ~/ trackHeight;
    if (index < 0 || index >= trackCount) return;

    final y = index * trackHeight;
    final dx = position.dx;
    final staticItem = staticDanmaku.value[index];
    if (staticItem != null &&
        staticItem.xPosition <= dx &&
        dx <= staticItem.xPosition + staticItem.width) {
      yield (y, staticItem);
    }

    for (final item in scrollDanmaku[index].reversed) {
      if (item.xPosition <= dx && dx <= item.xPosition + item.width) {
        yield (y, item);
      }
    }
  }

  (double, DanmakuItem<T>)? findSingleDanmaku(
    Offset position,
    double trackHeight,
  ) {
    if (!trackHeight.isFinite ||
        trackHeight <= 0 ||
        !position.dx.isFinite ||
        !position.dy.isFinite ||
        position.dy < 0) {
      return null;
    }
    final index = position.dy ~/ trackHeight;
    if (index < 0 || index >= trackCount) return null;

    final y = index * trackHeight;
    final dx = position.dx;
    final staticItem = staticDanmaku.value[index];
    if (staticItem != null &&
        staticItem.xPosition <= dx &&
        dx <= staticItem.xPosition + staticItem.width) {
      return (y, staticItem);
    }

    for (final item in scrollDanmaku[index].reversed) {
      if (item.xPosition <= dx && dx <= item.xPosition + item.width) {
        return (y, item);
      }
    }
    return null;
  }

  void _refreshStaticDanmaku() {
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    staticDanmaku.notifyListeners();
  }
}

extension<E> on List<E> {
  bool removeWhereUnsafe(bool Function(E) test) {
    var write = 0;
    final length = this.length;
    for (var read = 0; read < length; read++) {
      final element = this[read];
      if (!test(element)) {
        if (write < read) this[write] = element;
        write++;
      }
    }
    if (length == write) return false;
    this.length = write;
    return true;
  }
}

extension<T> on List<List<T>> {
  void changeLength(int length) {
    if (length > this.length) {
      addAll(List.generate(length - this.length, (_) => <T>[]));
    } else {
      this.length = length;
    }
  }
}
