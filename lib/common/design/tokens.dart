/// 统一尺寸。颜色一律取 AppTheme.of(context)，自动适配动态色与深浅模式。
abstract final class UiRadius {
  static const double card = 16, control = 12, chip = 10;
}

abstract final class UiSpace {
  static const double xs = 4, s = 8, m = 12, l = 16;
}

abstract final class UiSize {
  static const double touch = 44, tab = 36, icon = 22;
}

abstract final class UiText {
  static const double title = 20, body = 14, meta = 12;
}

const Duration uiMotion = Duration(milliseconds: 160);
