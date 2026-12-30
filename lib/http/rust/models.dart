import 'dart:convert';
import 'dart:typed_data';

/// Rust HTTP 请求的原始响应。
///
/// bodyBytes 保留响应原始字节，避免图片、压缩数据等内容被错误地按文本解码。
class RustHttpResponse {
  const RustHttpResponse({
    required this.statusCode,
    required this.url,
    required this.headers,
    required this.bodyBytes,
  });

  final int statusCode;
  final String url;
  final Map<String, String> headers;
  final Uint8List bodyBytes;

  String bodyText({bool allowMalformed = true}) =>
      utf8.decode(bodyBytes, allowMalformed: allowMalformed);

  Object? bodyJson() => jsonDecode(bodyText());
}

/// Rust 播放地址请求的响应，包含服务端返回的 Cookie。
class RustVideoUrlResponse {
  const RustVideoUrlResponse({
    required this.statusCode,
    required this.url,
    required this.setCookies,
    required this.data,
  });

  final int statusCode;
  final String url;
  final List<String> setCookies;
  final Map<String, dynamic> data;
}
