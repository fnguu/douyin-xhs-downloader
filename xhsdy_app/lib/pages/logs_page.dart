import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_log.dart';
import '../services/app_settings.dart';
import '../services/downloader.dart';
import '../theme.dart';

/// 运行日志：出问题时可直接复制/导出给开发者分析
class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  final _scroll = ScrollController();
  bool _onlyError = false;
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = AppLog.changes.listen((_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _toBottom());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _toBottom() {
    if (!_scroll.hasClients) return;
    _scroll.jumpTo(_scroll.position.maxScrollExtent);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ));
  }

  Future<void> _copyAll() async {
    final entries = _visible();
    final text = entries.isEmpty
        ? AppLog.all
        : '${AppLog.all}\n# —— 仅筛选视图 ——\n'
            '${entries.map((e) => e.line).join('\n')}';
    await Clipboard.setData(ClipboardData(text: text));
    _toast('日志已复制（${text.length} 字符）');
  }

  Future<void> _export() async {
    try {
      final name =
          'xiazaiqi-log-${DateTime.now().millisecondsSinceEpoch}.log';
      final saved = await Downloader.saveText(name, AppLog.all);
      _toast('已导出到 ${AppSettings.dirPath}/$saved');
    } catch (e) {
      _toast('导出失败：${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  List<LogEntry> _visible() {
    if (!_onlyError) return AppLog.entries;
    return AppLog.entries
        .where((e) => e.level == LogLevel.e || e.level == LogLevel.w)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('运行日志'),
        actions: [
          IconButton(
            tooltip: _onlyError ? '显示全部' : '只看异常',
            icon: Icon(_onlyError
                ? Icons.filter_alt_rounded
                : Icons.filter_alt_outlined),
            onPressed: () => setState(() => _onlyError = !_onlyError),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'copy') await _copyAll();
              if (v == 'export') await _export();
              if (v == 'clear') {
                AppLog.clear();
                setState(() {});
                _toast('日志已清空');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'copy', child: Text('复制全部')),
              PopupMenuItem(value: 'export', child: Text('导出到 Download')),
              PopupMenuItem(value: 'clear', child: Text('清空日志')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          _hint(),
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              decoration: BoxDecoration(
                color: const Color(0xFF10151C),
                borderRadius: BorderRadius.circular(12),
              ),
              child: _logList(),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: C.primary,
                        side: const BorderSide(color: C.primary),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9)),
                        minimumSize: const Size(0, 44),
                      ),
                      onPressed: _copyAll,
                      icon: const Icon(Icons.copy_all_rounded, size: 18),
                      label: const Text('复制全部'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: C.primary,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9)),
                        minimumSize: const Size(0, 44),
                      ),
                      onPressed: _export,
                      icon: const Icon(Icons.save_alt_rounded, size: 18),
                      label: const Text('导出日志'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _logList() {
    final list = _visible();
    if (list.isEmpty) {
      return const Center(
        child: Text('暂无日志',
            style: TextStyle(color: Colors.white54, fontSize: 13)),
      );
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final e = list[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: SelectableText(
            e.line,
            style: TextStyle(
              fontSize: 11,
              height: 1.45,
              fontFamily: 'monospace',
              color: switch (e.level) {
                LogLevel.e => const Color(0xFFFF8080),
                LogLevel.w => const Color(0xFFFFC46B),
                LogLevel.i => const Color(0xFF8FD6A8),
                LogLevel.d => const Color(0xFFA8B6C6),
              },
            ),
          ),
        );
      },
    );
  }

  Widget _hint() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: C.infoBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '共 ${AppLog.count} 条 · 出错时点「复制全部」发给我，'
        '或导出到 Download 后用文件管理器取。',
        style: const TextStyle(fontSize: 12, color: C.infoText, height: 1.5),
      ),
    );
  }
}
