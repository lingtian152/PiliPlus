import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/http/rust_http_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RustHttpResponse', () {
    test('decodes UTF-8 response text', () {
      final response = RustHttpResponse(
        statusCode: 200,
        url: 'https://example.com',
        headers: const {},
        bodyBytes: Uint8List.fromList(utf8.encode('你好')),
      );

      expect(response.bodyText(), '你好');
    });

    test('decodes JSON response bodies', () {
      final response = RustHttpResponse(
        statusCode: 200,
        url: 'https://example.com',
        headers: const {'content-type': 'application/json'},
        bodyBytes: Uint8List.fromList(utf8.encode('{"ok":true}')),
      );

      expect(response.bodyJson(), {'ok': true});
    });

    test('preserves binary response bytes', () {
      final bytes = Uint8List.fromList([0, 1, 127, 128, 255]);
      final response = RustHttpResponse(
        statusCode: 200,
        url: 'https://example.com/file',
        headers: const {},
        bodyBytes: bytes,
      );

      expect(response.bodyBytes, bytes);
    });
  });
}
