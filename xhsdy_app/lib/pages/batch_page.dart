import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/media_item.dart';
import '../services/downloader.dart';
import '../services/history_store.dart';
import '../services/parser.dart';
import '../theme.dart';
import 'result_page.dart';

class BatchPage extends StatefulWidget {
  const BatchPage({super.key});

  @override
  State<BatchPage> createState() => _BatchPageState();
}

class _BatchPageState extends State<BatchPage> {
  final _ctrl = TextEditingController();
  final _items = <MediaItem>[];
  final _errors = <String>[];
  bool _busy = false;
  String _status = '';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null && d!.text!.trim().isNotEmpty) {
      setState(() {
        _ctrl.text =
            (_ctrl.text.isEmpty ? '' : '${_ctrl.text}\n') + d.text!.trim();
      });
    }
  }

  List<String> _links() {
    return _ctrl.text
        .split(RegExp(r'[\n\r]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .map(Parser.extractUrl)
        .where(Parser.isSupported)
        .toList();
  }

  Future<void> _parseAll() async {
    final links = _links();
    if (links.isEmpty) {
      _toast('没有识别到可解析的链接');
      return;
    }
    setState(() {
      _busy = true;
      _items.clear();
      _errors.clear();
      _status = '解析中 0/${links.length}';
    });
    for (var i = 0; i < links.length; i++) {
      try {
        final it = await Parser.parse(links[i]);
        await HistoryStore.add(it);
        if (!mounted) return;
        setState(() {
          _items.add(it);
          _status = '解析中 ${i + 1}/${links.length}';
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _errors.add('${links[i]}\n${e.toString().replaceFirst('Exception: ', '')}');
          _status = '解析中 ${i + 1}/${links.length}';
        });
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = '完成：成功 ${_items.length} 条，失败 ${_errors.length} 条';
    });
  }

  /// 一条作品的全部媒体（视频 + 图集每张图）
  Future<int> _saveItem(MediaItem it) async {
    var n = 0;
    final q = it.bestVideo;
    if (q != null) {
      await Downloader.saveVideo(q.url, it.videoName());
      n++;
    }
    final total = it.images.length;
    for (var i = 0; i < total; i++) {
      await Downloader.saveImage(
        it.images[i].url,
        it.imageName(i + 1, total),
      );
      n++;
    }
    return n;
  }

  Future<void> _save(MediaItem it) async {
    try {
      final n = await _saveItem(it);
      _toast('已保存 $n 个文件到 ${Downloader.saveDirName}');
    } catch (e) {
      _toast('保存失败：${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  Future<void> _saveAll() async {
    final list = _items
        .where((e) => e.bestVideo != null || e.images.isNotEmpty)
        .toList();
    if (list.isEmpty) return;
    var files = 0;
    var ok = 0;
    for (final it in list) {
      try {
        files += await _saveItem(it);
        ok++;
      } catch (_) {
        // 单条失败不影响后续
      }
    }
    _toast('已保存 $ok/${list.length} 条（$files 个文件）到 ${Downloader.saveDirName}');
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('批量解析'),
        actions: [
          if (_items.any((e) => e.bestVideo != null))
            IconButton(
              tooltip: '全部保存',
              icon: const Icon(Icons.download_done_rounded),
              onPressed: _busy ? null : _saveAll,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: C.line),
            ),
            child: Column(
              children: [
                TextField(
                  controller: _ctrl,
                  minLines: 4,
                  maxLines: 10,
                  style: const TextStyle(fontSize: 13, height: 1.5),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: '每行一个链接，可一次粘贴多条\n'
                        'https://v.douyin.com/xxxx/\n'
                        'https://xhslink.cn/o/xxxx',
                    hintStyle: TextStyle(color: C.sub, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 42,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: C.text,
                            side: const BorderSide(color: C.line),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9)),
                          ),
                          icon: const Icon(Icons.content_paste_rounded,
                              size: 17),
                          label: const Text('粘贴'),
                          onPressed: _busy ? null : _paste,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 42,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: C.primary,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9)),
                          ),
                          onPressed: _busy ? null : _parseAll,
                          child: Text(_busy ? '解析中…' : '开始解析'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_busy || _status.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(_status,
                style: const TextStyle(fontSize: 12.5, color: C.sub)),
            if (_busy) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(minHeight: 4),
            ],
          ],
          const SizedBox(height: 12),
          ..._items.map(_card),
          ..._errors.map((e) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3F3),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(e,
                    style: const TextStyle(
                        fontSize: 11.5, color: Color(0xFFB3261E))),
              )),
        ],
      ),
    );
  }

  Widget _card(MediaItem it) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: C.line),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 50,
              height: 66,
              child: (it.cover ?? '').isEmpty
                  ? Container(color: const Color(0xFFEDEFF4))
                  : Image.network(it.cover!, fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          Container(color: const Color(0xFFEDEFF4))),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  it.title.isEmpty ? '（无文案）' : it.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.35),
                ),
                const SizedBox(height: 5),
                Text(
                  '${it.platformName} · ${it.author} · '
                  '${it.bestVideo?.display ?? '图集 ${it.images.length} 张'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: C.sub),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded, color: C.sub),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => ResultPage(item: it)),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.download_rounded, color: C.green),
            onPressed: () => _save(it),
          ),
        ],
      ),
    );
  }
}
