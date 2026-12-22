import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:material_ui/material_ui.dart';

/// Height of the small pointer on [DanmakuTip].
const double kDanmakuTipTriangleHeight = 5.6;

/// Draws a dark bubble with a pointer above a suspended danmaku action row.
class DanmakuTip extends SingleChildRenderObjectWidget {
  const DanmakuTip({super.key, this.offset = 0, super.child});

  /// Horizontal offset of the pointer relative to the bubble center.
  final double offset;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderDanmakuTip(offset: offset);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderObject renderObject,
  ) {
    (renderObject as _RenderDanmakuTip).offset = offset;
  }
}

class _RenderDanmakuTip extends RenderProxyBox {
  _RenderDanmakuTip({required this._offset});

  double _offset;
  double get offset => _offset;
  set offset(double value) {
    if (_offset == value) return;
    _offset = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final paint = Paint()
      ..color = const Color(0xB3000000)
      ..style = .fill;

    final radius = size.height / 2;
    const triangleBase = kDanmakuTipTriangleHeight * 2 / 3;

    final triangleCenterX = (size.width / 2 + _offset).clamp(
      radius + triangleBase,
      size.width - radius - triangleBase,
    );
    final path = Path()
      // Triangle pointing at the suspended danmaku.
      ..moveTo(triangleCenterX - triangleBase, 0)
      ..lineTo(triangleCenterX, -kDanmakuTipTriangleHeight)
      ..lineTo(triangleCenterX + triangleBase, 0)
      // Rounded bubble body.
      ..lineTo(size.width - radius, 0)
      ..arcToPoint(
        Offset(size.width - radius, size.height),
        radius: Radius.circular(radius),
      )
      ..lineTo(radius, size.height)
      ..arcToPoint(
        Offset(radius, 0),
        radius: Radius.circular(radius),
      )
      ..close();

    context.canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..drawPath(path, paint)
      ..drawPath(
        path,
        paint
          ..color = const Color(0x7EFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25,
      )
      ..restore();

    super.paint(context, offset);
  }
}
