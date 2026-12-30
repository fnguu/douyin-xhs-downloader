// 本地验证脚本：用同一套解析代码在桌面 Dart VM 上跑真实接口
// 用法：dart run tool/probe.dart "https://v.douyin.com/xxx/" [--save]
import 'dart:io';

import 'package:xhsdy_tool/models/media_item.dart';
import 'package:xhsdy_tool/services/app_log.dart';
import 'package:xhsdy_tool/services/net.dart';
import 'package:xhsdy_tool/services/parser.dart';

class _ProxyOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    final p = Platform.environment['HTTPS_PROXY'] ??
        Platform.environment['https_proxy'] ??
        Platform.environment['HTTP_PROXY'] ??
        Platform.environment['http_proxy'];
    if (p != null && p.isNotEmpty) {
      final uri = Uri.parse(p);
      client.findProxy = (_) => 'PROXY ${uri.host}:${uri.port}';
      client.badCertificateCallback = (_, __, ___) => true;
    }
    return client;
  }
}

Future<void> main(List<String> args) async {
  HttpOverrides.global = _ProxyOverrides();
  AppLog.echo = true;
  final flags = args.where((a) => a.startsWith('--')).toSet();
  final urls = args.where((a) => !a.startsWith('--')).toList();
  final url = urls.isNotEmpty ? urls.first : 'https://v.douyin.com/9jevQx8wu5M/';
  final doSave = flags.contains('--save');
  final sw = Stopwatch()..start();
  try {
    final item = await Parser.parse(url);
    log('平台      ${item.platformName}');
    log('ID        ${item.id}');
    log('作者      ${item.author}');
    log('文案      ${item.title}');
    log('发布时间  ${fmtDate(item.createTimeMs)}');
    log('标题      ${item.pageTitle}');
    log('清晰度    ${item.videos.length} 档');
    for (final v in item.videos) {
      log('   - ${v.display}${v.isOrigin ? '  [原画]' : ''}');
    }
    final n = item.images.length;
    log('图片      $n 张');
    for (var i = 0; i < n; i++) {
      final im = item.images[i];
      log('   ${i + 1}. ${im.sizeText}  ${item.imageFileName(i, n)}.jpg');
      log('      ${im.url.split('?').first}');
      if (doSave) {
        final f = await _save(im.url, item.imageFileName(i, n));
        log('      -> 已保存 ${f.path}  ${(f.lengthSync() / 1024).toStringAsFixed(0)} KB');
      } else {
        final len = await Net.headLength(im.url);
        log('      -> ${len != null && len > 0 ? '${(len / 1024).toStringAsFixed(0)} KB' : '大小未知'}');
      }
    }
    log('耗时      ${sw.elapsedMilliseconds} ms');
  } catch (e) {
    log('失败: $e');
    exitCode = 1;
  }
}

// ignore: avoid_print
void log(String s) => print(s);

/// 桌面侧验证：原样请求图片直链并落盘到 Downloads/Download
Future<File> _save(String url, String baseName) async {
  final dir = Directory(
      '${Platform.environment['USERPROFILE'] ?? '.'}/Downloads/Download');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  final f = File('${dir.path}/$baseName.jpg');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 25);
  try {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set(HttpHeaders.userAgentHeader, kUaMobile);
    req.headers.set('referer', url.contains('douyin') || url.contains('douyinpic')
        ? 'https://www.douyin.com/'
        : 'https://www.xiaohongshu.com/');
    final res = await req.close();
    if (res.statusCode >= 400) throw Exception('HTTP ${res.statusCode}');
    final sink = f.openWrite();
    await res.pipe(sink);
    await sink.flush();
    await sink.close();
    return f;
  } finally {
    client.close(force: true);
  }
}
