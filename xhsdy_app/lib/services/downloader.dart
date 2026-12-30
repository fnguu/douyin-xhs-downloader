import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

import 'app_log.dart';
import 'app_settings.dart';
import 'net.dart';

/// 下载到临时目录 -> 落到公共 Download 文件夹（可自定义子目录）
/// Android：走 MediaStore.Downloads（10+）或 /sdcard/Download（9-），无需额外权限
/// 桌面：写到系统「下载」目录
class Downloader {
  static const _channel = MethodChannel('hivitool/download');

  /// 当前保存位置，展示用（如 Download/下载器）
  static String get saveDirName => AppSettings.dirDisplay;

  /// 小红书图片 CDN 镜像（原图通道，非视频）
  static const _imgMirrors = [
    'sns-img-bd.xhscdn.com',
    'sns-img-hw.xhscdn.com',
    'ci.xiaohongshu.com',
  ];

  static bool _accessReady = false;

  /// 仅为旧系统回落相册时申请权限
  static Future<void> ensureAccess() async {
    if (_accessReady || !Platform.isAndroid) return;
    try {
      if (!await Gal.hasAccess(toAlbum: true)) {
        await Gal.requestAccess(toAlbum: true);
      }
      _accessReady = true;
    } catch (_) {
      _accessReady = true;
    }
  }

  /// 返回最终落地文件名（含扩展名）
  static Future<String> saveVideo(
    String url,
    String baseName, {
    void Function(double progress)? onProgress,
  }) async {
    final tmp = await _download(url, baseName, 'mp4', onProgress);
    try {
      return await _publish(tmp, tmp.uri.pathSegments.last, 'video/mp4');
    } finally {
      _tryDelete(tmp);
    }
  }

  static Future<String> saveImage(
    String url,
    String baseName, {
    void Function(double progress)? onProgress,
  }) async {
    final tmp = await _download(url, baseName, 'jpg', onProgress);
    try {
      return await _publish(tmp, tmp.uri.pathSegments.last, 'image/jpeg');
    } finally {
      _tryDelete(tmp);
    }
  }

  /// 文本类落盘（导出日志用）
  static Future<String> saveText(String baseName, String content) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${_safe(baseName)}.log');
    await file.writeAsString(content, flush: true);
    try {
      return await _publish(file, file.uri.pathSegments.last, 'text/plain');
    } finally {
      _tryDelete(file);
    }
  }

  /// 落盘到 Download（可带子目录）；Android 失败时回落到相册（HiviTool 相册）
  static Future<String> _publish(File tmp, String name, String mime) async {
    final sub = AppSettings.subDir;
    if (Platform.isAndroid) {
      try {
        final r = await _channel.invokeMethod<String>(
          'save',
          {'path': tmp.path, 'name': name, 'mime': mime, 'dir': sub},
        );
        if (r != null && r.isNotEmpty) {
          AppLog.i('save', '已写入 ${AppSettings.dirDisplay}/$r (${_kb(tmp)}KB)');
          return r;
        }
        throw Exception('未返回文件名');
      } catch (e) {
        AppLog.w('save', 'MediaStore 写入失败，回落相册：$e');
        await ensureAccess();
        if (mime.startsWith('video')) {
          await Gal.putVideo(tmp.path, album: 'HiviTool');
        } else {
          await Gal.putImage(tmp.path, album: 'HiviTool');
        }
        AppLog.i('save', '已写入相册 HiviTool/$name');
        return name;
      }
    }

    final root = await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
    final dir = sub.isEmpty
        ? root
        : Directory('${root.path}/${sub.replaceAll('/', Platform.pathSeparator)}');
    if (!await dir.exists()) await dir.create(recursive: true);
    final target = await _unique(File('${dir.path}/$name'));
    await tmp.copy(target.path);
    AppLog.i('save', '已写入 ${target.path}');
    return target.uri.pathSegments.last;
  }

  static Future<File> _unique(File f) async {
    if (!await f.exists()) return f;
    final name = f.uri.pathSegments.last;
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    var i = 1;
    while (true) {
      final c = File('${f.parent.path}/$base($i)$ext');
      if (!await c.exists()) return c;
      i++;
    }
  }

  static String _kb(File f) {
    try {
      return (f.lengthSync() / 1024).toStringAsFixed(0);
    } catch (_) {
      return '?';
    }
  }

  /// 这些 host 只要带了 Referer 就一律 403（实测：原画与转码档都一样），
  /// 必须什么 Referer 都不带；UA 反而是无所谓。
  static const _noRefererHosts = [
    'douyinvod.com',
    'douyincdn.com',
    'douyinvod.net',
    'bytecdn.cn',
    'byteicdn.com',
  ];

  /// 按站点挑 Referer；返回 null 表示不要带这个头。
  /// 小红书的图片 CDN 收到抖音 Referer 直接 403，反之亦然。
  @visibleForTesting
  static String? refererFor(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    if (host.isEmpty) return null;
    if (_noRefererHosts.any(host.endsWith)) return null;
    if (host.contains('xhscdn.com') ||
        host.contains('xiaohongshu.com') ||
        host.contains('rednote.com')) {
      return 'https://www.xiaohongshu.com/';
    }
    if (host.contains('douyin') ||
        host.contains('douyinpic') ||
        host.contains('iesdouyin')) {
      return 'https://www.douyin.com/';
    }
    return null;
  }

  static String _ua(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host.contains('douyin') || host.contains('douyinpic')
        ? kUaPc
        : kUaMobile;
  }

  /// 小红书图片换镜像重试（不同网络下 bd/hw 可达性不同）
  static List<String> _mirrors(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return [url];
    final host = u.host;
    final isXhsImg = host.startsWith('sns-img') ||
        host == 'ci.xiaohongshu.com' ||
        host == 'sns-webpic-qc.xhscdn.com';
    if (!isXhsImg) return [url];
    return [
      url,
      for (final h in _imgMirrors)
        if (h != host) u.replace(host: h).toString(),
    ];
  }

  static Future<File> _download(
    String url,
    String baseName,
    String ext,
    void Function(double)? onProgress,
  ) async {
    final urls = _mirrors(url);
    Object? last;
    for (var i = 0; i < urls.length; i++) {
      try {
        return await _downloadOnce(urls[i], baseName, ext, onProgress);
      } catch (e) {
        last = e;
        AppLog.w('dl', '第 ${i + 1}/${urls.length} 条直链失败 · '
            '${AppLog.briefUrl(urls[i])} · $e');
      }
    }
    AppLog.e('dl', '全部直链失败 ${AppLog.briefUrl(url)}', last);
    throw Exception('$last');
  }

  static Future<File> _downloadOnce(
    String url,
    String baseName,
    String ext,
    void Function(double)? onProgress,
  ) async {
    final dir = await getTemporaryDirectory();
    final name = _safe(baseName);
    final file = File('${dir.path}/$name.$ext');
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (_) {}
    }

    final sw = Stopwatch()..start();
    AppLog.d(
        'dl',
        '开始 $name.$ext <- ${AppLog.briefUrl(url)} '
        '· ref=${refererFor(url) ?? '不带'}');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25)
      ..idleTimeout = const Duration(seconds: 60);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.userAgentHeader, _ua(url));
      final ref = refererFor(url);
      if (ref != null) req.headers.set('referer', ref);
      final res = await req.close();
      if (res.statusCode >= 400) {
        await res.drain<void>();
        throw Exception('下载失败 HTTP ${res.statusCode}'
            '${res.statusCode == 403 ? '（直链可能已过期，重新解析一次）' : ''}');
      }
      final total = res.contentLength;
      final sink = file.openWrite();
      var got = 0;
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          got += chunk.length;
          if (onProgress != null && total > 0) {
            onProgress(got / total);
          }
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      if (got == 0) throw Exception('下载内容为空');
      AppLog.i('dl', '完成 ${(got / 1024).toStringAsFixed(0)}KB '
          '${sw.elapsedMilliseconds}ms ${AppLog.briefUrl(url)}');
      return file;
    } finally {
      client.close(force: true);
    }
  }

  static void _tryDelete(File f) {
    try {
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  static String _safe(String s) {
    var t = s.replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), '_').trim();
    t = t.replaceAll(RegExp(r'[. ]+$'), '');
    if (t.length > 80) t = t.substring(0, 80);
    return t.isEmpty ? 'media_${DateTime.now().millisecondsSinceEpoch}' : t;
  }
}
