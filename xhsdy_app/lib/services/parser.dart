import '../models/media_item.dart';
import 'douyin_parser.dart';
import 'xhs_parser.dart';

class Parser {
  /// 从分享文本里抽出链接
  static String extractUrl(String text) {
    final m = RegExp(r'https?://[^\s，,。、；;）)】\]"“”]+').firstMatch(text);
    if (m != null) return m.group(0)!;
    final m2 = RegExp(r'(?:v\.douyin\.com|xhslink\.[a-z]+)/[A-Za-z0-9_\-/]+')
        .firstMatch(text);
    if (m2 != null) return 'https://${m2.group(0)}';
    return text.trim();
  }

  static bool isSupported(String url) =>
      DouyinParser.match(url) || XhsParser.match(url);

  static Future<MediaItem> parse(String input) async {
    final url = extractUrl(input);
    if (url.isEmpty) throw Exception('请先粘贴分享链接');
    if (DouyinParser.match(url)) {
      return DouyinParser().parse(url);
    }
    if (XhsParser.match(url)) {
      return XhsParser().parse(url);
    }
    throw Exception('暂不支持该链接，目前支持抖音 / 小红书');
  }
}
