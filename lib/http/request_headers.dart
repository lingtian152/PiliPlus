import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';

/// Shared HTTP header policies.
///
/// API revalidation and media delivery deliberately use different policies:
/// API requests should revalidate, while media responses should not be stored.
abstract final class RequestHeaders {
  /// Ask the API/CDN to revalidate cached metadata and play URL responses.
  static const apiRevalidation = <String, String>{
    'cache-control': 'no-cache',
  };

  /// Prevent HTTP caches from storing media responses.
  static const mediaCachePolicy = <String, String>{
    'cache-control': 'no-store',
    'pragma': 'no-cache',
  };

  /// Default headers for direct mpv/CDN playback.
  static const media = <String, String>{
    'user-agent': BrowserUa.pc,
    'referer': HttpString.baseUrl,
    ...mediaCachePolicy,
  };
}
