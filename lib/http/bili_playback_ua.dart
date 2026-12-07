import 'dart:io' show Platform;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/utils/device_utils.dart';

/// Builds a playback User-Agent from the current device.
///
/// Android uses the existing BiliDroid app identity while filling the model
/// and OS release from the real device. Other platforms keep their browser UA.
abstract final class BiliPlaybackUa {
  static Future<String>? _cached;

  static Future<String> get() => _cached ??= _build();

  static Future<String> _build() async {
    if (Platform.isIOS) {
      try {
        final info = await DeviceInfoPlugin().iosInfo;
        final version = info.systemVersion.replaceAll('.', '_');
        final device = DeviceUtils.isTablet ? 'iPad' : 'iPhone';
        final osName = DeviceUtils.isTablet ? 'CPU OS' : 'CPU iPhone OS';
        return 'Mozilla/5.0 ($device; $osName $version like Mac OS X) '
            'AppleWebKit/605.1.15 (KHTML, like Gecko) '
            'Version/18.0 Mobile/15E148 Safari/604.1';
      } catch (_) {
        return BrowserUa.pc;
      }
    }
    if (!Platform.isAndroid) return BrowserUa.platform;

    try {
      final info = await DeviceInfoPlugin().androidInfo;
      final model = info.model.trim().replaceAll(RegExp(r'\s+'), '_');
      final osVersion = info.version.release;
      final isTablet = DeviceUtils.isTablet;
      final app = isTablet ? 'android_hd' : 'android';
      final build = isTablet ? '2001100' : '8430300';
      final version = isTablet ? '2.0.1' : '8.43.0';
      final deviceModel = model.isEmpty ? 'android' : model;

      return 'Mozilla/5.0 BiliDroid/$version (bbcallen@gmail.com) '
          'os/android model/$deviceModel mobi_app/$app build/$build '
          'channel/master innerVer/$build osVer/$osVersion network/2';
    } catch (_) {
      return 'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) '
          'os/android model/android mobi_app/android build/8430300 '
          'channel/master innerVer/8430300 osVer/15 network/2';
    }
  }
}
