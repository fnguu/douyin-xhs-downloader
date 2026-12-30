import 'dart:convert';

import '../models/media_item.dart';
import 'app_log.dart';
import 'net.dart';

/// 抖音解析：短链 -> aweme_id -> ttwid -> 分享页 SSR(_ROUTER_DATA) -> play 原画
class DouyinParser {
  static bool match(String url) =>
      url.contains('douyin.com') || url.contains('iesdouyin.com');

  static final _idRes = [
    RegExp(r'/video/(\d{15,})'),
    RegExp(r'/note/(\d{15,})'),
    RegExp(r'/share/video/(\d{15,})'),
    RegExp(r'modal_id=(\d{15,})'),
    RegExp(r'aweme_id=(\d{15,})'),
  ];

  Future<MediaItem> parse(String shareUrl) async {
    AppLog.i('douyin', '解析开始 ${AppLog.briefUrl(shareUrl)}');
    final landing = await Net.resolve(shareUrl);
    final id = _awemeId(landing) ?? _awemeId(shareUrl);
    AppLog.i('douyin', '落地页 ${AppLog.briefUrl(landing)} · aweme_id=$id');
    if (id == null) {
      AppLog.e('douyin', '未识别出 aweme_id');
      throw Exception('没识别出抖音作品 ID，请确认是作品分享链接');
    }

    final ttwid = await _ttwid();
    Map<String, dynamic>? item;
    for (final u in _candidates(landing, id)) {
      try {
        AppLog.d('douyin', '尝试分享页 ${AppLog.briefUrl(u)}');
        final r = await Net.fetch(
          u,
          ua: kUaMobile,
          headers: {
            'referer': 'https://www.douyin.com/',
            if (ttwid != null) 'cookie': 'ttwid=$ttwid',
          },
        );
        item = _itemFromHtml(r.body);
        if (item != null) break;
      } catch (_) {
        // 换下一个候选地址
      }
    }
    if (item == null) {
      AppLog.e('douyin', '所有分享页候选均未返回作品数据（可能被风控）');
      throw Exception('抖音分享页未返回作品数据（可能被风控，稍后重试）');
    }
    final descRaw = (item['desc'] as String?) ?? '';
    AppLog.i('douyin', '作品已取到 · aweme_type=${item['aweme_type']} · '
        'desc=${descRaw.length > 30 ? '${descRaw.substring(0, 30)}…' : descRaw}');

    final video = (item['video'] as Map?)?.cast<String, dynamic>();
    final play = (video?['play_addr'] as Map?)?.cast<String, dynamic>();
    final vid = play?['uri'] as String?;

    final createSec = (item['create_time'] as num?)?.toInt() ?? 0;
    final desc = (item['desc'] as String?)?.trim() ?? '';
    final author = ((item['author'] as Map?)?['nickname'] as String?) ?? '';
    final duration = ((item['duration'] as num?)?.toInt()) ??
        ((video?['duration'] as num?)?.toInt()) ??
        0;

    var qualities = <MediaQuality>[];
    // 图集作品的 play_addr.uri 是背景音乐 mp3，不是视频，跳过档位探测
    final isMusic = vid != null && vid.contains('.mp3');
    if (vid != null && vid.isNotEmpty && !isMusic) {
      qualities = await _qualities(vid);
    }

    final images = _images(item);

    String? cover;
    final cov = (video?['cover'] as Map?)?['url_list'];
    if (cov is List && cov.isNotEmpty) {
      cover = cov.first.toString();
    } else if ((item['cover'] as Map?)?['url_list'] is List) {
      final l = (item['cover'] as Map)['url_list'] as List;
      if (l.isNotEmpty) cover = l.first.toString();
    }

    AppLog.i('douyin', '解析完成 · 视频档位 ${qualities.length} · 图片 ${images.length} 张');
    if (qualities.isEmpty && images.isEmpty) {
      AppLog.e('douyin', '没有可下载的媒体');
      throw Exception('这条作品没有可下载的媒体');
    }

    return MediaItem(
      platform: 'douyin',
      id: id,
      title: desc,
      author: author,
      createTimeMs: createSec * 1000,
      shareUrl: shareUrl,
      videos: qualities,
      images: images,
      cover: cover,
      durationMs: duration,
    );
  }

  /// 图集原图：`images[].url_list` 带的是 tplv-dy-lqen-new:1440:2160 缩放模板，
  /// 只有 `img_bitrate[].images[].url_list` 里以 `~q80.jpeg` 结尾的直链才是未缩放原图
  /// （实测 2160×3240，比 1440×2160 模板大约 5 倍体积）。签名绑定路径，不能自行改写。
  List<ImageAsset> _images(Map<String, dynamic> item) {
    final raw = item['images'];
    if (raw is! List || raw.isEmpty) return const [];

    final originByIndex = <int, String>{};
    final bit = item['img_bitrate'];
    if (bit is List) {
      final gears = bit.whereType<Map>().toList()
        ..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
      for (final g in gears.reversed) {
        final imgs = g['images'];
        if (imgs is! List) continue;
        for (var i = 0; i < imgs.length; i++) {
          if (originByIndex.containsKey(i)) continue;
          final urls = (imgs[i] as Map?)?['url_list'];
          if (urls is! List) continue;
          for (final u in urls) {
            final s = u.toString();
            if (s.split('?').first.endsWith('~q80.jpeg')) {
              originByIndex[i] = s;
              break;
            }
          }
        }
      }
    }

    final out = <ImageAsset>[];
    for (var i = 0; i < raw.length; i++) {
      final m = raw[i] as Map?;
      final urls = m?['url_list'];
      var url = originByIndex[i];
      url ??= (urls is List && urls.isNotEmpty) ? urls.first.toString() : null;
      if (url == null || url.isEmpty) continue;
      // images[].width/height 是网页展示尺寸（1440×2160），并非原图尺寸，
      // 故不写入，界面统一按「原图」呈现
      final thumb =
          (urls is List && urls.isNotEmpty) ? urls.first.toString() : null;
      out.add(ImageAsset(url: url, thumbUrl: thumb));
    }
    return out;
  }

  String? _awemeId(String url) {
    for (final re in _idRes) {
      final m = re.firstMatch(url);
      if (m != null) return m.group(1);
    }
    return null;
  }

  List<String> _candidates(String landing, String id) {
    final out = <String>[];
    void add(String u) {
      if (u.isNotEmpty && !out.contains(u)) out.add(u);
    }

    if (landing.contains('iesdouyin.com') && landing.contains('/share/')) {
      add(landing);
    }
    add('https://www.iesdouyin.com/share/video/$id/');
    add('https://www.iesdouyin.com/share/note/$id/');
    return out;
  }

  /// 申请设备标识 ttwid；失败不致命，只是可能被降级
  Future<String?> _ttwid() async {
    return Net.postJsonCookie(
      'https://ttwid.bytedance.com/ttwid/union/register/',
      {
        'region': 'cn',
        'aid': 1768,
        'needFid': false,
        'service': 'www.ixigua.com',
        'migrate_info': {'ticket': '', 'source': 'node'},
        'cbUrlProtocol': 'https',
        'union': true,
      },
      cookieName: 'ttwid',
      ua: kUaPc,
    );
  }

  Map<String, dynamic>? _itemFromHtml(String html) {
    final m = RegExp(r'_ROUTER_DATA\s*=\s*(\{.*?\})\s*</script>', dotAll: true)
        .firstMatch(html);
    if (m == null) return null;
    final dynamic data;
    try {
      data = jsonDecode(m.group(1)!);
    } catch (_) {
      return null;
    }
    final ld = (data as Map?)?['loaderData'];
    if (ld is! Map) return null;
    for (final v in ld.values) {
      if (v is Map && v['videoInfoRes'] is Map) {
        final list = (v['videoInfoRes'] as Map)['item_list'];
        if (list is List && list.isNotEmpty && list.first is Map) {
          return Map<String, dynamic>.from(list.first as Map);
        }
      }
    }
    return null;
  }

  /// 逐个 ratio 试档：default 即原画（tos-cn-v-*），其余为转码
  Future<List<MediaQuality>> _qualities(String vid) async {
    final out = <MediaQuality>[];
    final seen = <String>{};
    const ratios = ['default', '1440p', '1080p', '720p', '540p'];
    for (final r in ratios) {
      final loc = await Net.location(
        'https://aweme.snssdk.com/aweme/v1/play/'
        '?video_id=$vid&ratio=$r&line=0',
        ua: kUaMobile,
        headers: {'referer': 'https://www.douyin.com/'},
      );
      if (loc == null || loc.isEmpty) continue;
      if (!seen.add(loc)) continue;
      final size = await Net.headLength(loc);
      final isOrigin = RegExp(r'tos-cn-v-[0-9a-f]').hasMatch(loc);
      out.add(MediaQuality(
        label: r == 'default' ? '原画' : r,
        url: loc,
        bytes: size,
        isOrigin: isOrigin,
      ));
    }
    return out;
  }
}
