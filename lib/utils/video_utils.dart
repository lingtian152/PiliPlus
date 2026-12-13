import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart'
    show AudioItem, VideoItem, FormatItem;
import 'package:PiliPlus/models_new/live/live_room_play_info/codec.dart';
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;

abstract final class VideoUtils {
  static CDNService cdnService = Pref.defaultCDNService;
  static String? liveCdnUrl = Pref.liveCdnUrl;
  static bool disableAudioCDN = Pref.disableAudioCDN;

  static const _proxyTf = 'proxy-tf-all-ws.bilivideo.com';

  static final _mirrorRegex = RegExp(
    r'^https?://(?:upos-\w+-(?!302)\w+|(?:upos|proxy)-tf-[^/]+)\.(?:bilivideo|akamaized)\.(?:com|net)/upgcxcode',
  );

  static final _mCdnTfRegex = RegExp(
    r'^https?://(?:(?:(?:\d{1,3}\.){3}\d{1,3}|[^/]+\.mcdn\.bilivideo\.(?:com|cn|net))(?:\:\d{1,5})?/v\d/resource)',
  );

  static String getCdnUrl(
    Iterable<String> urls, {
    CDNService? defaultCDNService,
    bool isAudio = false,
  }) {
    defaultCDNService ??= cdnService;

    if (defaultCDNService == CDNService.auto) {
      return urls.first;
    }

    if (defaultCDNService == CDNService.baseUrl) {
      return urls.first;
    }

    if (defaultCDNService == CDNService.akamai &&
        !(isAudio && disableAudioCDN)) {
      // Akamai URLs have their own signature (e.g. hdnts). Replacing another
      // CDN's host preserves the wrong signature and results in HTTP 403.
      // Keep the API-provided URL intact, including its encoded query string.
      return urls.firstWhere(
        (url) => Uri.tryParse(url)?.host == CDNService.akamai.host,
        orElse: () => urls.first,
      );
    }

    String? mcdnTf;
    String? mcdnUpgcxcode;

    String last = '';
    for (final url in urls) {
      last = url;
      if (_mirrorRegex.hasMatch(url)) {
        final uri = Uri.parse(url);
        if (uri.queryParameters['os'] == 'mcdn') {
          // upos-sz-mirrorcoso1.bilivideo.com os=mcdn
          mcdnUpgcxcode = url;
        } else {
          if (defaultCDNService == CDNService.backupUrl ||
              (isAudio && disableAudioCDN)) {
            return url;
          }
          return uri.replace(host: defaultCDNService.host).toString();
        }
      }

      if (_mCdnTfRegex.hasMatch(url)) {
        mcdnTf = url;
        continue;
      }

      // upos-\w*-302.* & bcache & mcdn host but upgcxcode path
      if (url.contains('/upgcxcode/')) {
        mcdnUpgcxcode = url;
        continue;
      }

      // may be deprecated
      if (url.contains('szbdyd.com')) {
        final uri = Uri.parse(url);
        final hostname =
            uri.queryParameters['xy_usource'] ?? defaultCDNService.host;
        return uri
            .replace(scheme: 'https', host: hostname, port: 443)
            .toString();
      }

      if (kDebugMode) {
        debugPrint('unknown cdn type: $url');
      }
    }

    return mcdnUpgcxcode == null
        ? mcdnTf == null
              ? last
              : Uri(
                  scheme: 'https',
                  host: _proxyTf,
                  queryParameters: {'url': mcdnTf},
                ).toString()
        : Uri.parse(mcdnUpgcxcode)
              .replace(host: defaultCDNService.host ?? CDNService.ali.host)
              .toString();
  }

  static const _autoCandidates = <CDNService>[
    CDNService.baseUrl,
    CDNService.backupUrl,
    CDNService.ali,
    CDNService.cos,
    CDNService.hw,
    CDNService.tf_hw,
    CDNService.tf_tx,
    CDNService.akamai,
  ];

  static CDNService? _autoService;
  static DateTime? _autoServiceAt;
  static const _autoServiceTtl = Duration(minutes: 10);

  /// Invalidates the automatic CDN choice after a network transition.
  static void resetCdnSelection() {
    _autoService = null;
    _autoServiceAt = null;
  }

  /// Picks the fastest CDN for [urls] when [CDNService.auto] is selected.
  ///
  /// Falls back to the API URL when probing fails. The chosen service is
  /// cached for a short time so playback only pays the probe cost once.
  static Future<String> getOptimizedCdnUrl(
    Iterable<String> urls, {
    CDNService? defaultCDNService,
    bool isAudio = false,
    bool forceRefresh = false,
  }) async {
    final service = defaultCDNService ?? cdnService;
    final urlList = urls.toList();
    if (urlList.isEmpty) return '';
    if (service != CDNService.auto ||
        Pref.enableSystemProxy ||
        Pref.badCertificateCallback) {
      return getCdnUrl(
        urlList,
        defaultCDNService: service,
        isAudio: isAudio,
      );
    }

    final cached = _autoService;
    if (!forceRefresh &&
        cached != null &&
        _autoServiceAt != null &&
        DateTime.now().difference(_autoServiceAt!) < _autoServiceTtl) {
      return getCdnUrl(
        urlList,
        defaultCDNService: cached,
        isAudio: isAudio,
      );
    }

    final candidates = <CDNService, String>{};
    for (final candidate in _autoCandidates) {
      final url = getCdnUrl(
        urlList,
        defaultCDNService: candidate,
        isAudio: isAudio,
      );
      if (url.isNotEmpty && !candidates.containsValue(url)) {
        candidates[candidate] = url;
      }
    }

    if (candidates.isEmpty) return urlList.first;
    if (candidates.length == 1) return candidates.values.first;

    final results = await Future.wait(
      candidates.entries.map((entry) async {
        final score = await _probeCdn(entry.value);
        return (service: entry.key, score: score);
      }),
    );

    CDNService? fastest;
    var fastestScore = 0.0;
    for (final result in results) {
      if (result.score > fastestScore) {
        fastestScore = result.score;
        fastest = result.service;
      }
    }

    if (fastest != null) {
      _autoService = fastest;
      _autoServiceAt = DateTime.now();
      return candidates[fastest]!;
    }

    // Keep the API-provided primary URL when every probe fails. The
    // backup selector can itself rewrite the first URL and is not a safe
    // fallback when all candidate hosts are unreachable.
    return urlList.first;
  }

  /// Measures a CDN using a small uncached range request.
  ///
  /// The score favors sustained transfer speed while penalizing slow
  /// time-to-first-byte. A CDN that responds quickly but stalls during the
  /// body read should not win over a consistently fast endpoint.
  static Future<double> _probeCdn(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 2)
      ..idleTimeout = const Duration(seconds: 1)
      ..maxConnectionsPerHost = 1;
    final stopwatch = Stopwatch()..start();
    try {
      final request = await client.getUrl(Uri.parse(url)).timeout(
        const Duration(seconds: 3),
      );
      request.headers
        ..set(HttpHeaders.userAgentHeader, BrowserUa.pc)
        ..set(HttpHeaders.refererHeader, HttpString.baseUrl)
        ..set(HttpHeaders.rangeHeader, 'bytes=0-131071')
        ..set(HttpHeaders.acceptEncodingHeader, 'identity')
        ..set(HttpHeaders.cacheControlHeader, 'no-cache');

      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      if (response.statusCode != HttpStatus.partialContent &&
          response.statusCode != HttpStatus.ok) {
        return 0;
      }

      final firstByteMs = stopwatch.elapsedMilliseconds;
      const sampleLimit = 128 * 1024;
      const minimumSample = 8 * 1024;
      var received = 0;
      await for (final chunk in response.timeout(
        const Duration(seconds: 2),
      )) {
        received += chunk.length.clamp(0, sampleLimit - received).toInt();
        if (received >= sampleLimit ||
            stopwatch.elapsedMilliseconds - firstByteMs >= 2000) {
          break;
        }
      }

      if (received < minimumSample) return 0;
      final transferMs = (stopwatch.elapsedMilliseconds - firstByteMs)
          .clamp(1, 1 << 31);
      final throughput = received / transferMs;
      final latencyFactor = 1000 / (1000 + firstByteMs);
      return throughput * latencyFactor;
    } on Object {
      return 0;
    } finally {
      client.close(force: true);
    }
  }

  static String getLiveCdnUrl(CodecItem e, {int index = 0}) {
    final urlInfo = e.urlInfo.getOrFirst(index);
    return (liveCdnUrl ?? urlInfo.host) + e.baseUrl + urlInfo.extra;
  }

  static VideoDecodeFormatType selectCodec(
    Iterable<String> codecs,
    List<VideoDecodeFormatType> preferCodecs,
  ) {
    if (preferCodecs.isNotEmpty) {
      int bestIndex = preferCodecs.length;
      for (final e in codecs) {
        for (int i = 0; i < bestIndex; i++) {
          if (preferCodecs[i].codes.any(e.startsWith)) {
            bestIndex = i;
            if (bestIndex == 0) {
              return preferCodecs[0];
            }
            break;
          }
        }
      }
      if (bestIndex < preferCodecs.length) {
        return preferCodecs[bestIndex];
      }
    }
    return VideoDecodeFormatType.fromString(codecs.first);
  }

  static int _findAvailableVideoQuality(
    List<VideoItem> videoList,
    List<int>? acceptQuality,
    int preferQuality,
  ) {
    final highestVideoQa = videoList.first.id;
    if (preferQuality >= highestVideoQa) {
      return highestVideoQa;
    }

    if (acceptQuality != null && acceptQuality.isNotEmpty) {
      return acceptQuality.findTargetMedia((e) => e, preferQuality);
    }

    return videoList.findTargetMedia((e) => e.id, preferQuality).quality.code;
  }

  static (
    int targetQuality,
    FormatItem targetFormat,
    VideoDecodeFormatType targetDecode,
    VideoItem targetVideo,
  )
  findTargetVideo(
    List<VideoItem> videoList,
    int preferQuality,
    List<int>? acceptQuality,
    List<FormatItem> supportFormats,
    List<VideoDecodeFormatType> preferCodecs,
  ) {
    assert(videoList.isNotEmpty);

    final targetQuality = _findAvailableVideoQuality(
      videoList,
      acceptQuality,
      preferQuality,
    );

    final targetFormat = supportFormats.firstWhere(
      (e) => e.quality == targetQuality,
      orElse: () => supportFormats.first,
    );

    final targetDecode = VideoUtils.selectCodec(
      targetFormat.codecs!,
      preferCodecs,
    );

    final targetQaVideoList = videoList
        .where((e) => e.id == targetQuality)
        .toList();

    final targetVideo = targetQaVideoList.firstWhere(
      (e) => targetDecode.codes.any(e.codecs!.startsWith),
      orElse: () => targetQaVideoList.first,
    );

    return (targetVideo.id, targetFormat, targetDecode, targetVideo);
  }

  static AudioItem findTargetAudio(
    List<AudioItem> audioList,
    int preferQuality,
  ) {
    assert(audioList.isNotEmpty);

    final preferredRank = AudioQuality.fromCode(preferQuality).rank;
    return audioList.findTargetMedia(
      (audio) => AudioQuality.fromCode(audio.id).rank,
      preferredRank,
    );
  }
}
