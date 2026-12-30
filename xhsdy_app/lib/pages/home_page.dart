import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/media_item.dart';
import '../services/history_store.dart';
import '../services/parser.dart';
import '../theme.dart';
import 'batch_page.dart';
import 'result_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _toast('剪贴板是空的');
      return;
    }
    setState(() {
      _ctrl.text = text;
      _ctrl.selection =
          TextSelection.collapsed(offset: _ctrl.text.length);
    });
  }

  Future<void> _parse([String? raw]) async {
    final input = (raw ?? _ctrl.text).trim();
    if (input.isEmpty) {
      _toast('请先粘贴分享链接');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final item = await Parser.parse(input);
      await HistoryStore.add(item);
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ResultPage(item: item)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('解析失败：${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          _header(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
              children: [
                _banner(),
                const SizedBox(height: 14),
                _inputCard(),
                const SizedBox(height: 14),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: C.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const BatchPage()),
                    ),
                    child: const Text(
                      '批量解析',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                const Text(
                  '功能特点',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: C.text,
                  ),
                ),
                const SizedBox(height: 10),
                _feature(Icons.bolt_rounded, '快速处理', '粘贴链接即刻解析，自动识别平台与作品类型'),
                _feature(Icons.hd_rounded, '原画下载', '优先取作者上传的原始文件，不是播放器转码流'),
                _feature(Icons.photo_library_outlined, '图集逐张保存', '多张图片分别展示、单独下载，也支持一键批量下载'),
                _feature(Icons.lock_outline_rounded, '本地解析', '不登录、不上传账号，解析与下载都在本机完成'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return Container(
      height: 52,
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          const SizedBox(width: 40),
          const Expanded(
            child: Text(
              '下载器',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: .2,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.download_rounded),
            tooltip: '批量解析',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const BatchPage()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _banner() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: C.infoBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          Row(
            children: [
              Icon(Icons.campaign_outlined, size: 18, color: C.primary),
              SizedBox(width: 6),
              Text(
                '怎么用？',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: C.infoText,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          SizedBox(height: 8),
          Text(
            '复制抖音或小红书的分享文案，粘贴到下面输入框，点「解析」即可。'
            '视频会给到原画档，图集可逐张保存。',
            style: TextStyle(
              color: C.infoText,
              height: 1.5,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _inputCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: C.line),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Icon(Icons.link_rounded, color: C.sub, size: 20),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  focusNode: _focus,
                  minLines: 2,
                  maxLines: 4,
                  style: const TextStyle(fontSize: 14, height: 1.4),
                  decoration: const InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: '粘贴分享链接/文案\n例如 https://v.douyin.com/xxxx/',
                    hintStyle: TextStyle(color: C.sub, fontSize: 13.5),
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 18, color: C.sub),
                onPressed: () => setState(() => _ctrl.clear()),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: C.text,
                      side: const BorderSide(color: C.line),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.content_paste_rounded, size: 18),
                    label: const Text('粘贴'),
                    onPressed: _paste,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 44,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: C.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.download_rounded, size: 18),
                    label: Text(_busy ? '解析中…' : '解析'),
                    onPressed: _busy ? null : () => _parse(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _feature(IconData icon, String title, String desc) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: C.line),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: C.infoBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: C.primary, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: C.text,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  desc,
                  style: const TextStyle(fontSize: 12.5, color: C.sub),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 供结果页复用的媒体类型标题
String mediaTitle(MediaItem item) {
  if (item.isVideo) {
    return item.images.isEmpty ? '视频 (1)' : '视频 (1) · 图 (${item.images.length})';
  }
  return '图集 (${item.images.length})';
}
