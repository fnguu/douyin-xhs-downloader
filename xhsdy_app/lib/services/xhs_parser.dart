import 'dart:convert';

import '../models/media_item.dart';
import 'app_log.dart';
import 'net.dart';

/// 小红书解析：短链 -> note_id(+xsec_token) -> 网页 __INITIAL_STATE__
/// -> video.consumer.originVideoKey 拼 CDN 得到原片
class XhsParser {
  static bool match(String url) =>
      url.contains('xhslink') ||
      url.contains('xiaohongshu.com') ||
      url.contains('rednote.com');

  static const _originHosts = [
    'sns-video-bd.xhscdn.com',
    'sns-video-hw.xhscdn.com',
    'sns-video-al.xhscdn.com',
  ];

  static final _idRe = RegExp(r'/(?:explore|discovery/item|item)/([0-9a-f]{24})');

  Future<MediaItem> parse(String shareUrl) async {
    AppLog.i('xhs', '解析开始 ${AppLog.briefUrl(shareUrl)}');
    final landing = await Net.resolve(shareUrl);
    final id = _noteId(landing) ?? _noteId(shareUrl);
    AppLog.i('xhs', '落地页 ${AppLog.briefUrl(landing)} · note_id=$id');
    if (id == null) {
      AppLog.e('xhs', '未识别出 note_id');
      throw Exception('没识别出小红书笔记 ID，请确认是笔记分享链接');
    }

    var note = await _loadNote(landing);
    if (note == null) {
      final alt = landing.contains('/discovery/item/')
          ? landing.replaceFirst('/discovery/item/', '/explore/')
          : 'https://www.xiaohongshu.com/explore/$id';
      note = await _loadNote(alt);
    }
    if (note == null) {
      AppLog.e('xhs', '页面未返回笔记数据（可能需登录/已删除/风控）');
      throw Exception('小红书页面未返回笔记数据（可能需要登录或笔记已删）');
    }
    AppLog.i('xhs', '笔记已取到 · type=${note['type']} · '
        'imageList=${(note['imageList'] as List?)?.length ?? 0} · '
        'video=${note['video'] != null}');

    final video = (note['video'] as Map?)?.cast<String, dynamic>();
    final qualities = <MediaQuality>[];

    // 1) 原片：originVideoKey -> sns-video-*.xhscdn.com/<key>
    final key = ((video?['consumer'] as Map?)?['originVideoKey'] as String?) ?? '';
    if (key.isNotEmpty) {
      for (final h in _originHosts) {
        final u = 'https://$h/$key';
        final size = await Net.headLength(u);
        if (size != null) {
          qualities.add(MediaQuality(
            label: '原画',
            url: u,
            bytes: size,
            isOrigin: true,
          ));
          break;
        }
      }
      if (qualities.isEmpty) {
        qualities.add(MediaQuality(
          label: '原画',
          url: 'https://${_originHosts.first}/$key',
          isOrigin: true,
        ));
      }
    }

    // 2) 转码档：media.stream.{h264,h265,...}[*].masterUrl
    final stream = ((video?['media'] as Map?)?['stream'] as Map?) ?? {};
    final tr = <({int px, int size, MediaQuality q})>[];
    stream.forEach((codec, arr) {
      if (arr is! List) return;
      for (final x in arr) {
        if (x is! Map) continue;
        final u = (x['masterUrl'] as String?) ??
            ((x['backupUrls'] as List?)?.isNotEmpty == true
                ? x['backupUrls'][0].toString()
                : null);
        if (u == null || u.isEmpty) continue;
        final w = (x['width'] as num?)?.toInt() ?? 0;
        final h = (x['height'] as num?)?.toInt() ?? 0;
        final sz = (x['size'] as num?)?.toInt() ?? 0;
        tr.add((
          px: w * h,
          size: sz,
          q: MediaQuality(
            label: '$w×$h $codec',
            url: u,
            bytes: sz > 0 ? sz : null,
          ),
        ));
      }
    });
    tr.sort((a, b) => a.px != b.px ? b.px.compareTo(a.px) : b.size.compareTo(a.size));
    final seen = qualities.map((e) => e.url).toSet();
    for (final t in tr) {
      if (seen.add(t.q.url)) qualities.add(t.q);
    }

    // 图片
    final images = <ImageAsset>[];
    final list = note['imageList'];
    if (list is List) {
      for (var i = 0; i < list.length; i++) {
        final im = list[i] as Map?;
        final url = _originalImage(im);
        if (url.isEmpty) {
          AppLog.w('xhs', '第 ${i + 1} 张图没有可用直链，已跳过');
          continue;
        }
        final thumb = _thumbOf(im);
        AppLog.d('xhs', '图 ${i + 1}/${list.length} ${AppLog.briefUrl(url)}');
        images.add(ImageAsset(
          url: url,
          thumbUrl: thumb,
          width: (im?['width'] as num?)?.toInt() ?? 0,
          height: (im?['height'] as num?)?.toInt() ?? 0,
        ));
      }
    }

    final user = (note['user'] as Map?) ?? {};
    final title = (note['title'] as String?)?.trim().isNotEmpty == true
        ? (note['title'] as String).trim()
        : (note['desc'] as String? ?? '').trim();

    return MediaItem(
      platform: 'xhs',
      id: id,
      title: title,
      author: (user['nickName'] as String?) ?? '',
      createTimeMs: (note['time'] as num?)?.toInt() ?? 0,
      shareUrl: shareUrl,
      videos: qualities,
      images: images,
      cover: images.isNotEmpty ? images.first.url : null,
      durationMs: (((video?['capa'] as Map?)?['duration'] as num?)?.toInt() ?? 0) *
          1000,
    );
  }

  String? _noteId(String url) {
    final m = _idRe.firstMatch(url);
    return m?.group(1);
  }

  /// 列表预览图：优先 H5_PRV（约 20~60KB），其次 H5_DTL（1080 宽）
  String? _thumbOf(Map? im) {
    final info = im?['infoList'];
    if (info is List) {
      String? prv;
      String? dtl;
      for (final e in info) {
        final m = e as Map?;
        final scene = m?['imageScene'];
        final u = m?['url'] as String?;
        if (u == null || u.isEmpty) continue;
        if (scene == 'H5_PRV') prv = u;
        if (scene == 'H5_DTL') dtl = u;
      }
      final picked = prv ?? dtl;
      if (picked != null) return picked.replaceFirst('http://', 'https://');
    }
    final raw = (im?['url'] as String?) ?? '';
    return raw.isEmpty ? null : raw.replaceFirst('http://', 'https://');
  }

  /// 小红书原图直链
  ///
  /// 注意：页面给的 `...!h5_1080jpg` 是 1080 宽 H5 图，**去掉 `!style` 后缀会 403**
  /// （实测 sns-webpic-qc 无后缀一律 403）。
  /// 正确做法是用 fileId 走图片 CDN 原图通道：
  ///   `https://sns-img-bd.xhscdn.com/<fileId>?imageView2/format/jpg`
  /// 该地址返回笔记标注的全尺寸原图（如 2304×3840），不带水印。
  String _originalImage(Map? im) {
    var fid = (im?['fileId'] as String?)?.trim() ?? '';
    final raw = (im?['url'] as String?) ?? '';
    if (fid.isEmpty && raw.contains('!')) {
      // 没给 fileId 时从 url 里抠：.../<fileId>!h5_1080jpg
      final path = raw.substring(0, raw.indexOf('!'));
      fid = path.substring(path.lastIndexOf('/') + 1);
    }
    if (fid.isNotEmpty && !fid.contains('/')) {
      return 'https://sns-img-bd.xhscdn.com/$fid?imageView2/format/jpg';
    }
    // 兜底：保留原始（含 !style）地址，切勿删后缀
    return raw;
  }

  Future<Map<String, dynamic>?> _loadNote(String url) async {
    try {
      final r = await Net.fetch(
        url,
        ua: kUaMobile,
        headers: {'referer': 'https://www.xiaohongshu.com/'},
      );
      return _noteFromHtml(r.body);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? _noteFromHtml(String html) {
    final m = RegExp(
      r'window\.__INITIAL_STATE__\s*=\s*(\{.*?\})\s*</script>',
      dotAll: true,
    ).firstMatch(html);
    if (m == null) return null;
    dynamic state;
    try {
      state = jsonDecode(m.group(1)!.replaceAll('undefined', 'null'));
    } catch (_) {
      return null;
    }
    final data = ((state as Map?)?['noteData'] as Map?)?['data'];
    if (data is! Map) return null;

    final direct = data['noteData'];
    if (direct is Map && direct['noteId'] != null) {
      return Map<String, dynamic>.from(direct);
    }
    final ndm = data['noteDetailMap'];
    if (ndm is Map) {
      for (final v in ndm.values) {
        if (v is Map && v['note'] is Map) {
          return Map<String, dynamic>.from(v['note'] as Map);
        }
      }
    }
    return null;
  }
}
