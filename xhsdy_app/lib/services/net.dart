import 'dart:convert';
import 'dart:io';

import 'app_log.dart';

const String kUaMobile =
    'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
    'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 '
    'Mobile/15E148 Safari/604.1';

const String kUaPc =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

class FetchResult {
  final String url;
  final String body;
  FetchResult(this.url, this.body);
}

class Net {
  static HttpClient _client() {
    final c = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 15);
    return c;
  }

  static void _applyHeaders(HttpClientRequest req, Map<String, String>? h,
      {String ua = kUaMobile}) {
    req.headers.set(HttpHeaders.userAgentHeader, h?['ua'] ?? ua);
    req.headers.set(HttpHeaders.acceptLanguageHeader, 'zh-CN,zh;q=0.9');
    if (h != null) {
      h.forEach((k, v) {
        if (k == 'ua') return;
        req.headers.set(k, v);
      });
    }
  }

  /// 跟随重定向抓取文本，返回最终 URL 与正文
  static Future<FetchResult> fetch(
    String url, {
    Map<String, String>? headers,
    String ua = kUaMobile,
    int maxRedirects = 8,
  }) async {
    final client = _client();
    final sw = Stopwatch()..start();
    try {
      var cur = Uri.parse(url);
      for (var i = 0; i <= maxRedirects; i++) {
        final req = await client.getUrl(cur);
        req.followRedirects = false;
        _applyHeaders(req, headers, ua: ua);
        final res = await req.close();
        if (res.isRedirect) {
          final loc = res.headers.value(HttpHeaders.locationHeader);
          await res.drain<void>();
          if (loc == null) break;
          final next = cur.resolve(loc);
          AppLog.d('net', 'GET ${AppLog.briefUrl(cur.toString())} '
              '-> ${res.statusCode} -> ${AppLog.briefUrl(next.toString())}');
          cur = next;
          continue;
        }
        if (res.statusCode >= 400) {
          await res.drain<void>();
          AppLog.e('net', 'GET ${AppLog.briefUrl(cur.toString())} '
              'HTTP ${res.statusCode} (${sw.elapsedMilliseconds}ms)');
          throw HttpException('HTTP ${res.statusCode}', uri: cur);
        }
        final bytes = await _readAll(res);
        AppLog.i('net', 'GET ${AppLog.briefUrl(cur.toString())} '
            '${res.statusCode} ${bytes.length}B ${sw.elapsedMilliseconds}ms');
        return FetchResult(
            cur.toString(), utf8.decode(bytes, allowMalformed: true));
      }
      AppLog.e('net', 'GET ${AppLog.briefUrl(url)} 重定向次数过多');
      throw Exception('重定向次数过多');
    } catch (e, st) {
      if (e is! HttpException) {
        AppLog.e('net', 'GET ${AppLog.briefUrl(url)} 失败', e, st);
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  /// 只解析最终 URL，不保留正文
  static Future<String> resolve(String url,
      {String ua = kUaMobile, int maxRedirects = 8}) async {
    final client = _client();
    try {
      var cur = Uri.parse(url);
      for (var i = 0; i <= maxRedirects; i++) {
        final req = await client.getUrl(cur);
        req.followRedirects = false;
        _applyHeaders(req, null, ua: ua);
        final res = await req.close();
        await res.drain<void>();
        final loc = res.headers.value(HttpHeaders.locationHeader);
        if (loc == null) {
          AppLog.i('net', 'RESOLVE ${AppLog.briefUrl(url)} => '
              '${AppLog.briefUrl(cur.toString())}');
          return cur.toString();
        }
        cur = cur.resolve(loc);
      }
      AppLog.w('net', 'RESOLVE ${AppLog.briefUrl(url)} 超过 $maxRedirects 跳');
      return cur.toString();
    } catch (e, st) {
      AppLog.e('net', 'RESOLVE ${AppLog.briefUrl(url)} 失败', e, st);
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  /// 拿 302 的 Location（不跟随），用于抖音 play 接口换档
  static Future<String?> location(String url,
      {Map<String, String>? headers, String ua = kUaMobile}) async {
    final client = _client();
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.followRedirects = false;
      _applyHeaders(req, headers, ua: ua);
      final res = await req.close();
      await res.drain<void>();
      final loc = res.headers.value(HttpHeaders.locationHeader);
      AppLog.d('net', 'LOC ${AppLog.briefUrl(url)} '
          '${res.statusCode} -> ${loc == null ? '无 Location' : AppLog.briefUrl(loc)}');
      return loc;
    } catch (e) {
      AppLog.w('net', 'LOC ${AppLog.briefUrl(url)} 失败 $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// HEAD 探体积
  static Future<int?> headLength(String url, {String ua = kUaPc}) async {
    final client = _client();
    try {
      final req = await client.headUrl(Uri.parse(url));
      req.followRedirects = true;
      _applyHeaders(req, null, ua: ua);
      final res = await req.close();
      await res.drain<void>();
      if (res.statusCode != 200) {
        AppLog.d('net', 'HEAD ${AppLog.briefUrl(url)} HTTP ${res.statusCode}');
        return null;
      }
      final len = res.headers.value(HttpHeaders.contentLengthHeader);
      final n = int.tryParse(len ?? '');
      return (n == null || n <= 0) ? null : n;
    } catch (e) {
      AppLog.d('net', 'HEAD ${AppLog.briefUrl(url)} 失败 $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// POST JSON，取回 Set-Cookie 中的指定 cookie 值
  static Future<String?> postJsonCookie(
    String url,
    Object body, {
    required String cookieName,
    String ua = kUaPc,
    Map<String, String>? headers,
  }) async {
    final client = _client();
    try {
      final req = await client.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      _applyHeaders(req, headers, ua: ua);
      req.write(jsonEncode(body));
      final res = await req.close();
      await res.drain<void>();
      final cookies = res.headers[HttpHeaders.setCookieHeader] ?? [];
      final re = RegExp('$cookieName=([^;]+)');
      for (final c in cookies) {
        final m = re.firstMatch(c);
        if (m != null) {
          AppLog.i('net', 'POST ${AppLog.briefUrl(url)} '
              '${res.statusCode} cookie $cookieName 已获取');
          return m.group(1);
        }
      }
      AppLog.w('net', 'POST ${AppLog.briefUrl(url)} '
          '${res.statusCode} 未拿到 $cookieName');
      return null;
    } catch (e) {
      AppLog.w('net', 'POST ${AppLog.briefUrl(url)} 失败 $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<int>> _readAll(HttpClientResponse res) async {
    final chunks = <int>[];
    await for (final c in res) {
      chunks.addAll(c);
    }
    return chunks;
  }
}
