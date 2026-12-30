import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/naming.dart';

/// 可配置项：保存目录（相对公共 Download 文件夹）与文件命名模板
///
/// 启动时一次性读入内存，之后同步读取；任何改动 revision +1，
/// 页面用 ValueListenableBuilder 监听即可刷新。
class AppSettings {
  static const _kDir = 'save_subdir_v1';
  static const _kName = 'name_template_v1';

  /// 公共下载目录名（Android 上是 Environment.DIRECTORY_DOWNLOADS）
  static const rootDirName = 'Download';

  /// 相对 Download 的子目录，空串表示直接放 Download 根目录
  static const defaultSubDir = '';

  /// 目录预设（值 -> 按钮文案）
  static const dirPresets = <String, String>{
    '': 'Download 根目录',
    '下载器': '下载器',
    '抖音': '抖音',
    '小红书': '小红书',
  };

  /// 任何设置变化都会 +1
  static final revision = ValueNotifier<int>(0);

  static String _subDir = defaultSubDir;

  /// 相对 Download 的子目录（'' 表示根目录）
  static String get subDir => _subDir;

  /// 当前命名模板
  static String get nameTemplate => currentNameTemplate;

  /// 展示用路径：Download 文件夹 / Download/下载器/抖音
  static String get dirDisplay =>
      _subDir.isEmpty ? '$rootDirName 文件夹' : '$rootDirName/$_subDir';

  /// 纯路径形式：Download / Download/下载器（拼文件名时用）
  static String get dirPath =>
      _subDir.isEmpty ? rootDirName : '$rootDirName/$_subDir';

  /// 展示用命名规则：优先显示预设的中文说明
  static String get templateDisplay =>
      kNamePresets[currentNameTemplate] ?? currentNameTemplate;

  static Future<void> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      _subDir = normalizeSubDir(sp.getString(_kDir) ?? defaultSubDir);
      currentNameTemplate =
          normalizeTemplate(sp.getString(_kName) ?? kDefaultNameTemplate);
    } catch (e) {
      debugPrint('AppSettings.load failed: $e');
    }
  }

  static Future<void> setSubDir(String raw) async {
    _subDir = normalizeSubDir(raw);
    revision.value++;
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kDir, _subDir);
  }

  static Future<void> setNameTemplate(String raw) async {
    currentNameTemplate = normalizeTemplate(raw);
    revision.value++;
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kName, currentNameTemplate);
  }

  static Future<void> resetNameTemplate() =>
      setNameTemplate(kDefaultNameTemplate);

  static Future<void> resetSubDir() => setSubDir(defaultSubDir);

  /// 规范化目录：去掉 Download 前缀、非法字符与多余的 /，最多 3 层
  static String normalizeSubDir(String raw) {
    var s = raw.replaceAll('\\', '/').trim();
    if (s.toLowerCase().startsWith('download/')) {
      s = s.substring('download/'.length);
    } else if (s.toLowerCase() == 'download') {
      s = '';
    }
    final segs = <String>[];
    for (final part in s.split('/')) {
      final p = part
          .replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), '_')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
      if (p.isEmpty || p == '.' || p == '..') continue;
      segs.add(p.length > 24 ? p.substring(0, 24) : p);
      if (segs.length >= 3) break;
    }
    return segs.join('/');
  }
}
