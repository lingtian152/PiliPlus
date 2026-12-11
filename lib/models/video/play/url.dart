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
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

/// B 站播放地址的类型。
enum CdnUrlKind {
  /// upos-xx-mirrorxx.bilivideo.com/upgcxcode，可安全替换 host
  mirror,

  /// Akamai 地址，自带 hdnts 签名，不能替换 host，也不能被替换成它
  akamai,

  /// upos 镜像但 os=mcdn / upos-xx-302 / bcache 等，路径为 upgcxcode
  upgcxcode,

  /// IP 或 *.mcdn.bilivideo.* 的 /v1/resource，只能走 proxy-tf
  mcdnTf,

  /// 旧的 szbdyd PCDN
  szbdyd,

  unknown,
}

final class CdnUrl {
  CdnUrl._(this.url, this.uri, this.kind);

  final String url;
  final Uri? uri;
  final CdnUrlKind kind;

  static final _mirrorRegex = RegExp(
    r'^https?://(?:upos-\w+-(?!302)\w+|(?:upos|proxy)-tf-[^/]+)\.(?:bilivideo|akamaized)\.(?:com|net)/upgcxcode',
  );

  static final _mcdnTfRegex = RegExp(
    r'^https?://(?:(?:(?:\d{1,3}\.){3}\d{1,3}|[^/]+\.mcdn\.bilivideo\.(?:com|cn|net))(?:\:\d{1,5})?/v\d/resource)',
  );

  factory CdnUrl.parse(String url) {
    final uri = Uri.tryParse(url);
    final CdnUrlKind kind;
    if (uri == null) {
      kind = CdnUrlKind.unknown;
    } else if (uri.host.endsWith('akamaized.net')) {
      kind = CdnUrlKind.akamai;
    } else if (_mirrorRegex.hasMatch(url)) {
      kind = uri.queryParameters['os'] == 'mcdn'
          ? CdnUrlKind.upgcxcode
          : CdnUrlKind.mirror;
    } else if (_mcdnTfRegex.hasMatch(url)) {
      kind = CdnUrlKind.mcdnTf;
    } else if (uri.path.contains('/upgcxcode/')) {
      kind = CdnUrlKind.upgcxcode;
    } else if (uri.host.contains('szbdyd.com')) {
      kind = CdnUrlKind.szbdyd;
    } else {
      kind = CdnUrlKind.unknown;
    }
    return CdnUrl._(url, uri, kind);
  }

  String withHost(String host) =>
      uri == null ? url : uri!.replace(host: host).toString();
}

abstract final class CdnResolver {
  static const _proxyTf = 'proxy-tf-all-ws.bilivideo.com';
  static final _defaultHost = CDNService.ali.host!;

  /// 根据 [service] 从 API 返回的 [urls]（第一个为 baseUrl，其余为 backupUrl）
  /// 中选出最终播放地址。永远不会抛异常；列表为空时返回 ''。
  ///
  /// [keepOriginal] 为 true（音频不跟随 CDN）时不改写 host。
  static String resolve(
    Iterable<String> urls,
    CDNService service, {
    bool keepOriginal = false,
  }) {
    final list = [
      for (final u in urls)
        if (u.isNotEmpty) CdnUrl.parse(u),
    ];
    if (list.isEmpty) return '';

    if (service == CDNService.auto || service == CDNService.baseUrl) {
      return list.first.url;
    }

    if (keepOriginal) {
      return _firstOf(list, CdnUrlKind.mirror)?.url ??
          _firstOf(list, CdnUrlKind.akamai)?.url ??
          list.first.url;
    }

    if (service == CDNService.akamai) {
      // Akamai 签名与其他 CDN 不通用，只能用 API 给出的 Akamai 地址
      return _firstOf(list, CdnUrlKind.akamai)?.url ?? list.first.url;
    }

    if (service == CDNService.backupUrl) {
      // 优先真正的备用地址（跳过 baseUrl），其次任意可直连的镜像
      return _firstOf(list.skip(1), CdnUrlKind.mirror)?.url ??
          _firstOf(list, CdnUrlKind.mirror)?.url ??
          _fallback(list, _defaultHost);
    }

    final host = service.host!;
    final mirror = _firstOf(list, CdnUrlKind.mirror);
    if (mirror != null) return mirror.withHost(host);
    return _fallback(list, host);
  }

  /// 没有可直接替换 host 的镜像时的兜底。
  static String _fallback(List<CdnUrl> list, String host) {
    final upg = _firstOf(list, CdnUrlKind.upgcxcode);
    if (upg != null) return upg.withHost(host);

    final szbdyd = _firstOf(list, CdnUrlKind.szbdyd);
    if (szbdyd?.uri case final uri?) {
      final target = uri.queryParameters['xy_usource'] ?? host;
      return uri
          .replace(scheme: 'https', host: target, port: 443)
          .toString();
    }

    final tf = _firstOf(list, CdnUrlKind.mcdnTf);
    if (tf != null) {
      return Uri(
        scheme: 'https',
        host: _proxyTf,
        queryParameters: {'url': tf.url},
      ).toString();
    }

    if (kDebugMode) {
      for (final e in list) {
        if (e.kind == CdnUrlKind.unknown) {
          debugPrint('unknown cdn type: ${e.url}');
        }
      }
    }
    return _firstOf(list, CdnUrlKind.akamai)?.url ?? list.first.url;
  }

  static CdnUrl? _firstOf(Iterable<CdnUrl> list, CdnUrlKind kind) {
    for (final e in list) {
      if (e.kind == kind) return e;
    }
    return null;
  }
}

/// [CDNService.auto] 的测速与缓存。
abstract final class CdnAutoSelector {
  static const candidates = <CDNService>[
    CDNService.baseUrl,
    CDNService.backupUrl,
    CDNService.ali,
    CDNService.cos,
    CDNService.hw,
    CDNService.tf_hw,
    CDNService.tf_tx,
    CDNService.akamai,
  ];

  static const _ttl = Duration(minutes: 10);

  /// 全部失败时的负缓存，避免每次起播都再等几秒测速
  static const _failureTtl = Duration(minutes: 1);

  static const _probeBytes = 64 * 1024;
  static const _probeBudget = Duration(milliseconds: 1500);
  static const _connectTimeout = Duration(seconds: 2);
  static const _responseTimeout = Duration(seconds: 3);

  static CDNService? _cached;
  static DateTime? _expiresAt;
  static Future<CDNService?>? _inFlight;

  static void invalidate() {
    _cached = null;
    _expiresAt = null;
  }

  /// 返回最快的 CDN；全部失败返回 null。
  /// 并发调用（例如视频和音频同时起播）共享同一次测速。
  static Future<CDNService?> select(
    List<String> urls, {
    bool forceRefresh = false,
  }) {
    final expiresAt = _expiresAt;
    if (!forceRefresh &&
        expiresAt != null &&
        DateTime.now().isBefore(expiresAt)) {
      return Future.value(_cached);
    }
    return _inFlight ??= _probeAll(urls).whenComplete(() => _inFlight = null);
  }

  static Future<CDNService?> _probeAll(List<String> urls) async {
    // 去重：多个 service 解析出同一个 URL 时只测一次
    final byUrl = <String, CDNService>{};
    for (final service in candidates) {
      final url = CdnResolver.resolve(urls, service);
      if (url.isNotEmpty) byUrl.putIfAbsent(url, () => service);
    }

    final client = HttpClient()
      ..connectionTimeout = _connectTimeout
      ..maxConnectionsPerHost = 2;
    try {
      final results = await Future.wait(
        byUrl.entries.map(
          (e) async => (service: e.value, score: await _probe(client, e.key)),
        ),
      );

      CDNService? best;
      var bestScore = 0.0;
      for (final r in results) {
        if (r.score > bestScore) {
          bestScore = r.score;
          best = r.service;
        }
      }

      _cached = best;
      _expiresAt = DateTime.now().add(best == null ? _failureTtl : _ttl);
      if (kDebugMode) {
        debugPrint(
          '[CDN] auto -> ${best?.name ?? 'none'} '
          '(${bestScore.toStringAsFixed(1)} B/ms) $results',
        );
      }
      return best;
    } finally {
      client.close(force: true);
    }
  }

  /// 返回 bytes/ms；失败返回 0。
  static Future<double> _probe(HttpClient client, String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return 0;
    final stopwatch = Stopwatch()..start();
    try {
      final request = await client.getUrl(uri);
      request.headers
        ..set(HttpHeaders.userAgentHeader, BrowserUa.pc)
        ..set(HttpHeaders.refererHeader, HttpString.baseUrl)
        ..set(HttpHeaders.rangeHeader, 'bytes=0-${_probeBytes - 1}');
      final response = await request.close().timeout(_responseTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return 0;
      }

      var received = 0;
      await for (final chunk in response.timeout(_responseTimeout)) {
        received += chunk.length;
        if (received >= _probeBytes ||
            stopwatch.elapsed >= _probeBudget) {
          break;
        }
      }
      if (received == 0) return 0;
      final elapsed = stopwatch.elapsedMilliseconds < 1
          ? 1
          : stopwatch.elapsedMilliseconds;
      return received / elapsed;
    } on Object {
      return 0;
    }
  }
}

abstract final class VideoUtils {
  static CDNService cdnService = Pref.defaultCDNService;
  static String? liveCdnUrl = Pref.liveCdnUrl;
  static bool disableAudioCDN = Pref.disableAudioCDN;

  /// 统一修改 CDN 设置：内存 + 持久化 + 清空自动优选缓存。
  static Future<void> setCdnService(CDNService service) {
    cdnService = service;
    CdnAutoSelector.invalidate();
    return GStorage.setting.put(SettingBoxKey.CDNService, service.name);
  }

  /// 同步选择 CDN URL（不测速）。[CDNService.auto] 时返回 API 原始地址。
  static String getCdnUrl(
    Iterable<String> urls, {
    CDNService? defaultCDNService,
    bool isAudio = false,
  }) => CdnResolver.resolve(
    urls,
    defaultCDNService ?? cdnService,
    keepOriginal: isAudio && disableAudioCDN,
  );

  /// 异步选择 CDN URL；[CDNService.auto] 时测速选出最快节点。
  static Future<String> getOptimizedCdnUrl(
    Iterable<String> urls, {
    CDNService? defaultCDNService,
    bool isAudio = false,
    bool forceRefresh = false,
  }) async {
    final service = defaultCDNService ?? cdnService;
    final keepOriginal = isAudio && disableAudioCDN;
    if (service != CDNService.auto ||
        keepOriginal ||
        Pref.enableSystemProxy ||
        Pref.badCertificateCallback) {
      return CdnResolver.resolve(urls, service, keepOriginal: keepOriginal);
    }
    final list = urls.where((e) => e.isNotEmpty).toList();
    if (list.isEmpty) return '';
    final chosen = await CdnAutoSelector.select(
      list,
      forceRefresh: forceRefresh,
    );
    return CdnResolver.resolve(list, chosen ?? CDNService.backupUrl);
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