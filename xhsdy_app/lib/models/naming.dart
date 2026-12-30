/// 文件名规则（纯 Dart，不依赖 Flutter，桌面 CLI / 探针脚本也能复用）
///
/// 规则由「模板 + 占位符」拼出来，模板值存在 [currentNameTemplate]，
/// 由 AppSettings 在启动时从本地存储灌入。
library;

const kDefaultNameTemplate = '{time}_{caption}';

/// 命名的常用预设（模板 -> 中文说明）
const kNamePresets = <String, String>{
  '{time}_{caption}': '上传时间_文案',
  '{caption}': '仅文案',
  '{author}_{caption}': '作者_文案',
  '{time}_{author}_{caption}': '时间_作者_文案',
  '{platform}_{time}_{caption}': '平台_时间_文案',
  '{date}_{caption}': '日期_文案',
};

/// 可用占位符及含义
const kNamingPlaceholders = <String, String>{
  '{time}': '上传时间 2026-11-15_02-39-27',
  '{date}': '日期 2026-11-15',
  '{caption}': '作品文案（去掉 # 与非法字符）',
  '{author}': '作者昵称',
  '{platform}': '平台 抖音 / 小红书',
  '{id}': '作品 ID',
  '{index}': '序号（图集第几张，从 1 起）',
};

/// 当前命名模板（AppSettings 负责持久化）
String currentNameTemplate = kDefaultNameTemplate;

/// 模板规范化：空串回落默认值
String normalizeTemplate(String raw) {
  final t = raw.trim();
  return t.isEmpty ? kDefaultNameTemplate : t;
}

/// 清洗单段文案：去掉文件名非法字符、井号与多余空白
String cleanSegment(String s, {int limit = 60}) {
  var t = s.replaceAll(RegExp(r'[\uD800-\uDFFF]'), '');
  t = t.replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), ' ');
  t = t.replaceAll('#', '');
  t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  t = t.replaceAll(RegExp(r'^[ .]+|[ .]+$'), '');
  if (t.length > limit) t = t.substring(0, limit).trim();
  return t;
}

/// 把模板渲染成文件名主体（不含扩展名）
String renderNameTemplate(
  String template, {
  required String time,
  required String date,
  required String caption,
  required String author,
  required String platform,
  required String id,
  int? index,
}) {
  final tpl = normalizeTemplate(template);
  final hasIndex = tpl.contains('{index}');
  var out = tpl
      .replaceAll('{time}', time)
      .replaceAll('{date}', date)
      .replaceAll('{caption}', cleanSegment(caption))
      .replaceAll('{author}', cleanSegment(author, limit: 30))
      .replaceAll('{platform}', platform)
      .replaceAll('{id}', id);
  if (hasIndex) out = out.replaceAll('{index}', '${index ?? 1}');
  // 未知占位符直接丢掉，避免出现 {xxx} 这种脏名字
  out = out.replaceAll(RegExp(r'\{[a-zA-Z_]+\}'), '');
  out = out
      .replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'[_\-\s]{2,}'), '_')
      .replaceAll(RegExp(r'^[_\-\s.]+|[_\-\s.]+$'), '')
      .trim();
  if (out.isEmpty) out = time.isEmpty ? 'media' : time;
  if (out.length > 70) out = out.substring(0, 70).trim();
  return out;
}
