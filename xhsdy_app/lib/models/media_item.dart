import 'naming.dart';

/// 抖音 / 小红书 解析结果模型
class MediaQuality {
  final String label; // 原画 / 1440p / 1080p / 2160×3840
  final String url;
  final int? bytes;
  final bool isOrigin;

  const MediaQuality({
    required this.label,
    required this.url,
    this.bytes,
    this.isOrigin = false,
  });

  String get sizeText {
    final b = bytes;
    if (b == null || b <= 0) return '';
    if (b >= 1024 * 1024 * 1024) {
      return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
    }
    return '${(b / 1024 / 1024).toStringAsFixed(2)} MB';
  }

  String get display => sizeText.isEmpty ? label : '$label $sizeText';
}

/// 单张图片（图集里的一张）
class ImageAsset {
  final String url; // 原图直链（下载用）
  final String? thumbUrl; // 列表预览用小图（可选，加载更快）
  final int width;
  final int height;

  const ImageAsset({
    required this.url,
    this.thumbUrl,
    this.width = 0,
    this.height = 0,
  });

  String get sizeText =>
      (width > 0 && height > 0) ? '$width×$height' : '原图';

  Map<String, dynamic> toJson() => {
        'url': url,
        'thumbUrl': thumbUrl,
        'width': width,
        'height': height,
      };

  factory ImageAsset.fromJson(Map j) => ImageAsset(
        url: j['url'] as String? ?? '',
        thumbUrl: j['thumbUrl'] as String?,
        width: (j['width'] as num?)?.toInt() ?? 0,
        height: (j['height'] as num?)?.toInt() ?? 0,
      );

  /// 兼容旧记录（纯 URL 字符串）与新结构（对象）
  static List<ImageAsset> listFrom(Object? raw) {
    if (raw is! List) return const [];
    final out = <ImageAsset>[];
    for (final e in raw) {
      if (e is String) {
        if (e.isNotEmpty) out.add(ImageAsset(url: e));
      } else if (e is Map) {
        final a = ImageAsset.fromJson(e);
        if (a.url.isNotEmpty) out.add(a);
      }
    }
    return out;
  }
}

class MediaItem {
  final String platform; // douyin | xhs
  final String id;
  final String title;
  final String author;
  final int createTimeMs;
  final String shareUrl;
  final List<MediaQuality> videos;
  final List<ImageAsset> images;
  final String? cover;
  final int durationMs;

  MediaItem({
    required this.platform,
    required this.id,
    required this.title,
    required this.author,
    required this.createTimeMs,
    required this.shareUrl,
    this.videos = const [],
    this.images = const [],
    this.cover,
    this.durationMs = 0,
  });

  bool get isVideo => videos.isNotEmpty;

  bool get isGallery => videos.isEmpty && images.isNotEmpty;

  /// 图片文件名：多张时追加 _1 _2 …（模板里写了 {index} 则由模板决定）
  String imageFileName(int index, int total) => imageName(index + 1, total);

  /// 页面标题：图集 (3) / 视频 (1) · 图 (3)
  String get pageTitle {
    if (videos.isEmpty && images.isNotEmpty) return '图集 (${images.length})';
    if (videos.isNotEmpty && images.isNotEmpty) {
      return '视频 (1) · 图 (${images.length})';
    }
    return '视频 (1)';
  }

  String get platformName => platform == 'douyin' ? '抖音' : '小红书';

  /// 按当前（或指定）模板生成文件名主体，不含扩展名
  /// 默认模板 `{time}_{caption}` → 2026-11-15_02-39-27_天狼星
  String fileName({String? template, int? index}) {
    return renderNameTemplate(
      template ?? currentNameTemplate,
      time: fmtStamp(createTimeMs),
      date: fmtDay(createTimeMs),
      caption: title,
      author: author,
      platform: platformName,
      id: id,
      index: index,
    );
  }

  /// 视频文件名主体
  String videoName() => fileName();

  /// 图集第 [index] 张（1 起）的文件名主体
  String imageName(int index, int total) {
    final tpl = currentNameTemplate;
    final base = fileName(template: tpl, index: index);
    // 模板里没写 {index} 时，多图自动补 _1 _2 …
    if (tpl.contains('{index}') || total <= 1) return base;
    return '${base}_$index';
  }

  /// 兼容旧调用：视频/单图的文件名主体
  String get fileBaseName => fileName();

  MediaQuality? get bestVideo {
    if (videos.isEmpty) return null;
    final origin = videos.where((v) => v.isOrigin).toList();
    return origin.isNotEmpty ? origin.first : videos.first;
  }

  Map<String, dynamic> toJson() => {
        'platform': platform,
        'id': id,
        'title': title,
        'author': author,
        'createTimeMs': createTimeMs,
        'shareUrl': shareUrl,
        'videos': videos
            .map((v) => {
                  'label': v.label,
                  'url': v.url,
                  'bytes': v.bytes,
                  'isOrigin': v.isOrigin,
                })
            .toList(),
        'images': images.map((e) => e.toJson()).toList(),
        'cover': cover,
        'durationMs': durationMs,
      };

  factory MediaItem.fromJson(Map<String, dynamic> j) => MediaItem(
        platform: j['platform'] as String? ?? 'douyin',
        id: j['id'] as String? ?? '',
        title: j['title'] as String? ?? '',
        author: j['author'] as String? ?? '',
        createTimeMs: (j['createTimeMs'] as num?)?.toInt() ?? 0,
        shareUrl: j['shareUrl'] as String? ?? '',
        videos: ((j['videos'] as List?) ?? [])
            .whereType<Map>()
            .map((e) => MediaQuality(
                  label: e['label'] as String? ?? '',
                  url: e['url'] as String? ?? '',
                  bytes: (e['bytes'] as num?)?.toInt(),
                  isOrigin: e['isOrigin'] as bool? ?? false,
                ))
            .toList(),
        images: ImageAsset.listFrom(j['images']),
        cover: j['cover'] as String?,
        durationMs: (j['durationMs'] as num?)?.toInt() ?? 0,
      );
}

String _two(int v) => v.toString().padLeft(2, '0');

/// 2026-11-15_02-39-27
String fmtStamp(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(
      ms <= 0 ? DateTime.now().millisecondsSinceEpoch : ms);
  return '${d.year}-${_two(d.month)}-${_two(d.day)}_'
      '${_two(d.hour)}-${_two(d.minute)}-${_two(d.second)}';
}

/// 2026-11-15
String fmtDay(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(
      ms <= 0 ? DateTime.now().millisecondsSinceEpoch : ms);
  return '${d.year}-${_two(d.month)}-${_two(d.day)}';
}

String fmtDate(int ms) {
  if (ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.year}-${_two(d.month)}-${_two(d.day)} '
      '${_two(d.hour)}:${_two(d.minute)}';
}

/// 文案清洗：去掉非法字符与话题井号，压掉多余空白
String sanitizeCaption(String s, {int limit = 60}) =>
    cleanSegment(s, limit: limit);
