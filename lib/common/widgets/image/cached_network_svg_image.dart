// code from cached_network_svg_image;

import 'dart:developer';

import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:flutter/foundation.dart' show kDebugMode, mapEquals;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

class CachedNetworkSVGImage extends StatefulWidget {
  CachedNetworkSVGImage(
    this._url, {
    Key? key,
    this._cacheKey,
    this._placeholder,
    this._errorBuilder,
    this._width,
    this._height,
    this._headers,
    this._fit = BoxFit.contain,
    this._alignment = Alignment.center,
    this._matchTextDirection = false,
    this._allowDrawingOutsideViewBox = false,
    this._semanticsLabel,
    this._excludeFromSemantics = false,
    this._theme = const SvgTheme(),
    this._colorFilter,
    this._placeholderBuilder,
  }) : super(key: key ?? ValueKey(_cacheKey ?? _url));

  final String _url;
  final String? _cacheKey;
  final Widget? _placeholder;
  final WidgetBuilder? _errorBuilder;
  final double? _width;
  final double? _height;
  final Map<String, String>? _headers;
  final BoxFit _fit;
  final AlignmentGeometry _alignment;
  final bool _matchTextDirection;
  final bool _allowDrawingOutsideViewBox;
  final String? _semanticsLabel;
  final bool _excludeFromSemantics;
  final SvgTheme _theme;
  final ColorFilter? _colorFilter;
  final WidgetBuilder? _placeholderBuilder;

  @override
  State<CachedNetworkSVGImage> createState() => _CachedNetworkSVGImageState();

  static String _generateKeyFromUrl(String url) => url.split('?').first;
}

class _CachedNetworkSVGImageState extends State<CachedNetworkSVGImage> {
  bool _isLoading = true;
  bool _isError = false;
  String? _svgString;
  late String _cacheKey;
  double? height;
  late TextScaler textScaler;
  int _loadGeneration = 0;

  static final _sizeRegExp = RegExp(r'height="([\d\.]+)([c-x]{2})?"');

  @override
  void initState() {
    super.initState();
    _cacheKey = _resolveCacheKey(widget);
    _loadImage();
  }

  String _resolveCacheKey(CachedNetworkSVGImage widget) =>
      widget._cacheKey ??
      CachedNetworkSVGImage._generateKeyFromUrl(widget._url);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    textScaler = MediaQuery.textScalerOf(context);
  }

  @override
  void didUpdateWidget(covariant CachedNetworkSVGImage oldWidget) {
    super.didUpdateWidget(oldWidget);

    final requestChanged =
        oldWidget._url != widget._url ||
        oldWidget._cacheKey != widget._cacheKey ||
        !mapEquals(oldWidget._headers, widget._headers);

    if (requestChanged) {
      _cacheKey = _resolveCacheKey(widget);
      _isLoading = true;
      _isError = false;
      _svgString = null;
      height = null;
      _loadImage();
    }
  }

  Future<void> _loadImage() async {
    final generation = ++_loadGeneration;
    final requestWidget = widget;
    final cacheKey = _cacheKey;

    try {
      final file = await CacheManager.manager.getSingleFile(
        requestWidget._url,
        key: cacheKey,
        headers: requestWidget._headers ?? const {},
      );
      final svg = await file.readAsString();

      if (!mounted || generation != _loadGeneration) return;

      double? imageHeight;
      if (requestWidget._width == null && requestWidget._height == null) {
        final match = _sizeRegExp.firstMatch(svg);
        if (match != null) {
          imageHeight = double.parse(match.group(1)!);
          final suffix = match.group(2);
          if (suffix != null) {
            imageHeight *= switch (suffix) {
              'em' => textScaler.scale(requestWidget._theme.fontSize),
              'ex' => textScaler.scale(requestWidget._theme.xHeight),
              'pt' => 1.25,
              'pc' => 15.0,
              'mm' => 3.543307,
              'cm' => 35.43307,
              'in' => 90.0,
              _ => 1.0,
            };
          }
        }
      }

      setState(() {
        _svgString = svg;
        height = imageHeight;
        _isLoading = false;
        _isError = false;
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      if (kDebugMode) log('CachedNetworkSVGImage: $e');

      setState(() {
        _isError = true;
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    // Invalidate any in-flight request before the State is disposed.
    _loadGeneration++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget._width,
      height: widget._height,
      child: _buildImage(),
    );
  }

  Widget? _buildImage() {
    if (_isLoading) return _buildPlaceholderWidget();

    if (_isError) return _buildErrorWidget();

    return _buildSVGImage();
  }

  Widget _buildPlaceholderWidget() => Center(child: widget._placeholder);

  Widget _buildErrorWidget() =>
      Center(child: widget._errorBuilder?.call(context));

  Widget? _buildSVGImage() {
    if (_svgString == null) {
      return Center(child: widget._placeholderBuilder?.call(context));
    }

    return SvgPicture.string(
      _svgString!,
      fit: widget._fit,
      width: widget._width,
      height: widget._height ?? height,
      alignment: widget._alignment,
      matchTextDirection: widget._matchTextDirection,
      allowDrawingOutsideViewBox: widget._allowDrawingOutsideViewBox,
      semanticsLabel: widget._semanticsLabel,
      excludeFromSemantics: widget._excludeFromSemantics,
      colorFilter: widget._colorFilter,
      placeholderBuilder: widget._placeholderBuilder,
      theme: widget._theme,
    );
  }
}
