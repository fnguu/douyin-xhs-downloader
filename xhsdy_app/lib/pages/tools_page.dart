import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../models/naming.dart';
import '../services/app_settings.dart';
import '../theme.dart';
import 'batch_page.dart';

class ToolsPage extends StatelessWidget {
  const ToolsPage({super.key});

  static Future<int> _clearCache() async {
    var n = 0;
    try {
      final dir = await getTemporaryDirectory();
      final list = dir.listSync();
      for (final f in list) {
        if (f is File) {
          try {
            f.deleteSync();
            n++;
          } catch (_) {}
        }
      }
    } catch (_) {}
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[
      _entry(
        icon: Icons.queue_rounded,
        title: '批量解析',
        desc: '一次粘贴多条链接，按原画档批量保存',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const BatchPage()),
        ),
      ),
      ValueListenableBuilder<int>(
        valueListenable: AppSettings.revision,
        builder: (_, __, ___) => _entry(
          icon: Icons.drive_file_rename_outline_rounded,
          title: '命名规则',
          desc: '${AppSettings.templateDisplay}，例：${_sampleName()}',
          onTap: () => _showRule(context),
        ),
      ),
      _entry(
        icon: Icons.cleaning_services_outlined,
        title: '清理临时缓存',
        desc: '删除下载过程中的临时文件，不影响 Download 已保存内容',
        onTap: () async {
          final n = await _clearCache();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('已清理 $n 个临时文件')),
            );
          }
        },
      ),
      _entry(
        icon: Icons.help_outline_rounded,
        title: '支持的链接',
        desc: '查看目前支持解析的链接形式',
        onTap: () => _showSupport(context),
      ),
    ];

    return SafeArea(
      child: Column(
        children: [
          Container(
            height: 52,
            color: Colors.white,
            alignment: Alignment.center,
            child: const Text('工具',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                ...items,
                const SizedBox(height: 8),
                const Text('解析原理',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: C.text)),
                const SizedBox(height: 8),
                _detailCard(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _entry({
    required IconData icon,
    required String title,
    required String desc,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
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
                    Text(title,
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text(desc,
                        style: const TextStyle(fontSize: 12.5, color: C.sub)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: C.sub),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: C.line),
      ),
      child: const Text(
        '抖音：短链 → 作品 ID → 申请设备标识 → 分享页 SSR 数据 → '
        '播放接口 ratio=default 取原始上传档。\n\n'
        '小红书：短链 → 笔记 ID → 网页初始数据 → originVideoKey 拼 CDN 取原片。\n\n'
        '两者都不需要登录，也不经过任何第三方服务器，请求直接发往平台。',
        style: TextStyle(fontSize: 12.5, height: 1.7, color: C.text),
      ),
    );
  }

  void _showRule(BuildContext ctx) {
    final tpl = AppSettings.nameTemplate;
    final sample = _sampleName();
    final rows = kNamingPlaceholders.entries
        .map((e) => '${e.key}  ${e.value}')
        .join('\n');
    showDialog<void>(
      context: ctx,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('文件命名规则'),
        content: SingleChildScrollView(
          child: Text(
            '当前模板：$tpl\n'
            '（${AppSettings.templateDisplay}）\n\n'
            '示例：$sample.mp4\n\n'
            '可用占位符：\n$rows\n\n'
            '文件名里的非法字符会被替换，文案最长保留 60 字；'
            '图集多张时自动补 _1、_2 …（模板里写了 {index} 则按模板来）。\n\n'
            '保存目录：${AppSettings.dirDisplay}\n\n'
            '想改命名或保存位置，到「设置 → 保存」里点对应项即可。',
            style: const TextStyle(fontSize: 13, height: 1.7),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
        ],
      ),
    );
  }

  static String _sampleName() => renderNameTemplate(
        AppSettings.nameTemplate,
        time: '2026-11-15_02-39-27',
        date: '2026-11-15',
        caption: '天狼星',
        author: '小水一号',
        platform: '抖音',
        id: '7300000000000000000',
      );

  void _showSupport(BuildContext ctx) {
    showDialog<void>(
      context: ctx,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('支持的链接'),
        content: const SingleChildScrollView(
          child: Text(
            '抖音\n'
            '· v.douyin.com/xxxxx（短链）\n'
            '· www.douyin.com/video/xxxx\n'
            '· www.iesdouyin.com/share/video/xxxx\n\n'
            '小红书\n'
            '· xhslink.cn/o/xxxxx\n'
            '· xhslink.com/xxxxx\n'
            '· www.xiaohongshu.com/explore/xxxx\n'
            '· www.xiaohongshu.com/discovery/item/xxxx\n\n'
            '直接粘贴 App 里复制的整段分享文案也可以，会自动提取链接。',
            style: TextStyle(fontSize: 13, height: 1.7),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
        ],
      ),
    );
  }
}
