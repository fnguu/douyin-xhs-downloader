import 'dart:async';
import 'dart:io';

enum LogLevel { d, i, w, e }

class LogEntry {
  final DateTime time;
  final LogLevel level;
  final String tag;
  final String message;

  LogEntry(this.level, this.tag, this.message) : time = DateTime.now();

  String get stamp {
    String two(int v) => v.toString().padLeft(2, '0');
    String three(int v) => v.toString().padLeft(3, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}.'
        '${three(time.millisecond)}';
  }

  String get line => '$stamp ${level.name.toUpperCase()}/$tag $message';
}

/// 轻量日志：内存环形缓冲 + 按天落盘，供出问题时排查。
/// 纯 Dart 实现（不依赖 Flutter），桌面 CLI 也能直接复用。
class AppLog {
  static const int maxEntries = 3000;
  static const String logDirName = 'logs';

  static final List<LogEntry> _entries = [];
  static final StreamController<void> _changes =
      StreamController<void>.broadcast();

  /// 日志有新内容时触发，UI 订阅刷新
  static Stream<void> get changes => _changes.stream;

  /// 调试时同时打到控制台
  static bool echo = false;

  static File? _file;
  static Directory? _dir;
  static Timer? _flushTimer;
  static int _unflushed = 0;

  static List<LogEntry> get entries =>
      List<LogEntry>.unmodifiable(_entries);

  static int get count => _entries.length;

  /// 绑定日志目录（由 App 启动时传入可写目录）
  static Future<void> attachDirectory(Directory base) async {
    try {
      final dir = Directory('${base.path}/$logDirName');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      _dir = dir;
      _file = File('${dir.path}/${_fileName(DateTime.now())}');
      _cleanupOldFiles(dir);
      i('app', '日志文件 ${_file!.path}');
    } catch (e) {
      w('app', '日志目录不可用，仅内存记录：$e');
    }
  }

  static void bootInfo() {
    i('app', '启动 · ${Platform.operatingSystem} '
        '${Platform.operatingSystemVersion} · pid=$pid');
  }

  static String _fileName(DateTime d) =>
      'app-${d.year}${d.month.toString().padLeft(2, '0')}'
      '${d.day.toString().padLeft(2, '0')}.log';

  /// 只留最近 5 个日志文件
  static void _cleanupOldFiles(Directory dir) {
    try {
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.log'))
          .toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (var i = 5; i < files.length; i++) {
        files[i].deleteSync();
      }
    } catch (_) {}
  }

  static void d(String tag, String msg) => _add(LogLevel.d, tag, msg);
  static void i(String tag, String msg) => _add(LogLevel.i, tag, msg);
  static void w(String tag, String msg) => _add(LogLevel.w, tag, msg);
  static void e(String tag, String msg, [Object? error, StackTrace? st]) {
    final buf = StringBuffer(msg);
    if (error != null) buf.write(' · $error');
    if (st != null) {
      buf.write('\n${st.toString().split('\n').take(6).join('\n')}');
    }
    _add(LogLevel.e, tag, buf.toString());
  }

  static void _add(LogLevel level, String tag, String msg) {
    _entries.add(LogEntry(level, tag, msg));
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
    if (!_changes.isClosed) _changes.add(null);
    _unflushed++;
    _scheduleFlush();
    if (echo) {
      // ignore: avoid_print
      print(_entries.last.line);
    }
  }

  static void _scheduleFlush() {
    _flushTimer?.cancel();
    _flushTimer = Timer(const Duration(seconds: 2), flush);
  }

  /// 把未落盘内容追加写入文件
  static Future<void> flush() async {
    final f = _file;
    if (f == null || _unflushed <= 0) return;
    final n = _unflushed;
    _unflushed = 0;
    try {
      final tail = _entries.length >= n
          ? _entries.sublist(_entries.length - n)
          : _entries;
      await f.writeAsString(
        '${tail.map((e) => e.line).join('\n')}\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      _unflushed += n;
    }
  }

  static String get all {
    final buf = StringBuffer();
    buf.writeln('# 下载器 运行日志');
    buf.writeln('# 导出时间 ${DateTime.now()}');
    buf.writeln('# 共 ${_entries.length} 条');
    buf.writeln();
    for (final e in _entries) {
      buf.writeln(e.line);
    }
    return buf.toString();
  }

  static void clear() {
    _entries.clear();
    _unflushed = 0;
    if (!_changes.isClosed) _changes.add(null);
    try {
      _file?.writeAsStringSync('');
    } catch (_) {}
  }

  static String? get directoryPath => _dir?.path;

  /// URL 精简：保留 host+path（可区分 ~q80.jpeg / !h5_1080jpg 这类差异），
  /// 查询串只留前 60 字符，避免日志被超长签名刷屏
  static String briefUrl(String url, {int max = 200}) {
    final u = Uri.tryParse(url);
    if (u == null) return url;
    final base = '${u.host}${u.path}';
    var s = base;
    if (u.query.isNotEmpty) {
      final q = u.query.length > 60
          ? '${u.query.substring(0, 60)}…(${u.query.length})'
          : u.query;
      s = '$base?$q';
    }
    return s.length > max ? '${s.substring(0, max)}…' : s;
  }
}
