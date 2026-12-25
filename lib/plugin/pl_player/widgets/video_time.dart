import 'dart:ui' as ui;

import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:flutter/semantics.dart' show SemanticsConfiguration;
import 'package:material_ui/material_ui.dart';

/// Displays the current playback position and total duration.
///
/// The label is rendered directly as a paragraph so it can keep a stable
/// width while the position updates, avoiding layout jitter in the control
/// bar and remaining a cheap repaint boundary.
class VideoTimeLabel extends LeafRenderObjectWidget {
  const VideoTimeLabel({
    super.key,
    required this.position,
    required this.duration,
  });

  final String position;
  final String duration;

  static final double _fontSize = PlatformUtils.isDesktop ? 12 : 10;

  @override
  RenderBox createRenderObject(BuildContext context) => _RenderVideoTime(
    fontSize: MediaQuery.textScalerOf(context).scale(_fontSize),
    position: position,
    duration: duration,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderBox renderObject,
  ) {
    (renderObject as _RenderVideoTime)
      ..position = position
      ..duration = duration;
  }
}

class _RenderVideoTime extends RenderBox {
  _RenderVideoTime({
    required this._fontSize,
    required this._position,
    required this._duration,
  });

  final double _fontSize;

  String _duration;
  set duration(String value) {
    if (_duration == value) return;
    _duration = value;
    final paragraph = _buildParagraph(_durationColor, _duration, _fontSize);
    if (paragraph.maxIntrinsicWidth != _cache?.maxIntrinsicWidth) {
      markNeedsLayout();
    } else {
      markNeedsSemanticsUpdate();
    }
    _cache?.dispose();
    _cache = paragraph;
  }

  String _position;
  set position(String value) {
    _position = value;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  static const _positionColor = Colors.white;
  static const _durationColor = Color(0xFFB8C0CA);

  ui.Paragraph? _cache;

  static ui.Paragraph _buildParagraph(
    Color color,
    String time,
    double fontSize,
  ) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w500,
              height: 1.4,
              fontFamily: 'Monospace',
            ),
          )
          ..pushStyle(
            ui.TextStyle(
              color: color,
              fontSize: fontSize,
              fontWeight: FontWeight.w500,
              height: 1.4,
              fontFamily: 'Monospace',
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          )
          ..addText(time);
    return builder.build()
      ..layout(const ui.ParagraphConstraints(width: .infinity));
  }

  @override
  ui.Size computeDryLayout(covariant BoxConstraints constraints) {
    final paragraph = _cache ??= _buildParagraph(
      _durationColor,
      _duration,
      _fontSize,
    );
    return Size(paragraph.maxIntrinsicWidth, paragraph.height * 2);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..textDirection = .ltr
      ..label = 'position:$_position\nduration:$_duration';
  }

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
  }

  @override
  void paint(PaintingContext context, ui.Offset offset) {
    final para = _buildParagraph(_positionColor, _position, _fontSize);
    context.canvas
      ..drawParagraph(
        para,
        Offset(
          offset.dx + _cache!.maxIntrinsicWidth - para.maxIntrinsicWidth,
          offset.dy,
        ),
      )
      ..drawParagraph(_cache!, Offset(offset.dx, offset.dy + para.height));
    para.dispose();
  }

  @override
  void dispose() {
    _cache?.dispose();
    _cache = null;
    super.dispose();
  }

  @override
  bool get isRepaintBoundary => true;
}
