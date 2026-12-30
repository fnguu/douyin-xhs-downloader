import 'package:flutter/material.dart';

import '../models/media_item.dart';
import '../models/naming.dart';
import '../services/app_settings.dart';
import '../services/history_store.dart';
import '../theme.dart';
import 'logs_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          Container(
            height: 52,
            color: Colors.white,
            alignment: Alignment.center,
            child: const Text('设置',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
          Expanded(
            child: ValueListenableBuilder<int>(
              valueListenable: AppSettings.revision,
              builder: (context, _, __) => ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  _group('保存', [
                    _row(
                      context,
                      Icons.download_outlined,
                      '保存目录',
                      AppSettings.dirDisplay,
                      onTap: _editDir,
                    ),
                    _row(
                      context,
                      Icons.drive_file_rename_outline_rounded,
                      '文件命名',
                      AppSettings.templateDisplay,
                      onTap: _editName,
                    ),
                  ]),
                  const SizedBox(height: 12),
                  _group('诊断', [
                    _row(context, Icons.receipt_long_outlined, '运行日志',
                        '出问题可复制给我', onTap: () {
                      Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const LogsPage(),
                      ));
                    }, trailingText: '查看'),
                  ]),
                  const SizedBox(height: 12),
                  _group('数据', [
                    _row(context, Icons.history_rounded, '解析历史', '仅保存在本机',
                        onTap: _clearHistory, trailingText: '清空'),
                  ]),
                  const SizedBox(height: 12),
                  _group('关于', [
                    _row(context, Icons.info_outline_rounded, '版本', '1.3.1'),
                    _row(context, Icons.code_rounded, '解析方式', '本地直连平台接口'),
                  ]),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: C.infoBg,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Text(
                      '本工具仅用于个人保存自己的作品或已获授权的素材，请尊重原作者版权，'
                      '不要用于二次分发或商业用途。',
                      style: TextStyle(
                          fontSize: 12.5, height: 1.7, color: C.infoText),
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

  // ---------------- 保存目录 ----------------

  Future<void> _editDir() async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => const _DirDialog(),
    );
    if (result == null) return;
    await AppSettings.setSubDir(result);
    _toast('保存目录已改为 ${AppSettings.dirDisplay}');
  }

  // ---------------- 文件命名 ----------------

  Future<void> _editName() async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => const _NameDialog(),
    );
    if (result == null) return;
    await AppSettings.setNameTemplate(result);
    _toast('文件命名已改为 ${AppSettings.templateDisplay}');
  }

  // ---------------- 解析历史 ----------------

  Future<void> _clearHistory() async {
    final list = await HistoryStore.load();
    if (!mounted) return;
    if (list.isEmpty) {
      _toast('还没有解析记录');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('清空解析历史？', style: TextStyle(fontSize: 17)),
        content: Text(
          '将删除本机保存的 ${list.length} 条解析记录。\n'
          '已下载到 ${AppSettings.dirDisplay} 的文件不会被删除。',
          style: const TextStyle(fontSize: 13, height: 1.7),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE5484D),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await HistoryStore.clear();
    _toast('解析历史已清空');
  }

  // ---------------- 通用 ----------------

  Widget _group(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(title,
              style: const TextStyle(fontSize: 13, color: C.sub)),
        ),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: C.line),
          ),
          child: Column(children: children),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    IconData icon,
    String title,
    String value, {
    VoidCallback? onTap,
    String? trailingText,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 19, color: C.sub),
            const SizedBox(width: 10),
            Expanded(
              child: Text(title,
                  style: const TextStyle(fontSize: 14, color: C.text)),
            ),
            Flexible(
              child: Text(
                trailingText ?? value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  color: trailingText != null ? C.primary : C.sub,
                ),
              ),
            ),
            if (onTap == null)
              const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Icon(Icons.lock_outline_rounded,
                    size: 13, color: C.sub),
              )
            else
              const Padding(
                padding: EdgeInsets.only(left: 2),
                child: Icon(Icons.chevron_right_rounded,
                    size: 16, color: C.sub),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------- 保存目录弹窗 ----------------

class _DirDialog extends StatefulWidget {
  const _DirDialog();

  @override
  State<_DirDialog> createState() => _DirDialogState();
}

class _DirDialogState extends State<_DirDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: AppSettings.subDir);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sub = AppSettings.normalizeSubDir(_ctrl.text);
    final preview = sub.isEmpty ? 'Download 文件夹' : 'Download/$sub';
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: const Text('保存目录', style: TextStyle(fontSize: 17)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '文件默认保存到公共 Download 文件夹，也可以在这里指定子目录。',
              style: TextStyle(fontSize: 12.5, height: 1.6, color: C.sub),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                isDense: true,
                labelText: '子目录（相对 Download）',
                hintText: '留空表示直接放在 Download 根目录',
                helperText: '可用 / 分多层，最多 3 层',
                helperStyle: TextStyle(fontSize: 11.5, color: C.sub),
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            const Text('常用位置',
                style: TextStyle(fontSize: 12.5, color: C.sub)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final e in AppSettings.dirPresets.entries)
                  _PickChip(
                    label: e.value,
                    selected: sub == e.key,
                    onTap: () => setState(() => _ctrl.text = e.key),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: C.infoBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '将保存到：$preview',
                style: const TextStyle(
                    fontSize: 12, color: C.infoText, height: 1.5),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() => _ctrl.text = ''),
          child: const Text('根目录'),
        ),
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _ctrl.text),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

// ---------------- 文件命名弹窗 ----------------

class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: AppSettings.nameTemplate);

  final _sample = MediaItem(
    platform: 'douyin',
    id: '7300000000000000000',
    title: '来台州找华顶 #华顶带你游台州',
    author: '小水一号',
    createTimeMs: DateTime(2026, 11, 15, 2, 39, 27).millisecondsSinceEpoch,
    shareUrl: '',
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _insert(String token) {
    final text = _ctrl.text;
    final sel = _ctrl.selection;
    final start = sel.start >= 0 ? sel.start : text.length;
    final end = sel.end >= 0 ? sel.end : text.length;
    _ctrl.text = text.replaceRange(start, end, token);
    _ctrl.selection = TextSelection.collapsed(offset: start + token.length);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tpl = normalizeTemplate(_ctrl.text);
    final preview = _sample.fileName(template: tpl);
    final imgPreview = tpl.contains('{index}')
        ? _sample.fileName(template: tpl, index: 1)
        : '${preview}_1';
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: const Text('文件命名', style: TextStyle(fontSize: 17)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                isDense: true,
                labelText: '命名模板',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            const Text('常用模板',
                style: TextStyle(fontSize: 12.5, color: C.sub)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final e in kNamePresets.entries)
                  _PickChip(
                    label: e.value,
                    selected: _ctrl.text.trim() == e.key,
                    onTap: () => setState(() => _ctrl.text = e.key),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            const Text('可插入的占位符（点一下插到光标处）',
                style: TextStyle(fontSize: 12.5, color: C.sub)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final e in kNamingPlaceholders.entries)
                  Tooltip(
                    message: e.value,
                    child: _PickChip(
                      label: e.key,
                      selected: false,
                      onTap: () => _insert(e.key),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: C.infoBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('预览',
                      style: TextStyle(fontSize: 11.5, color: C.infoText)),
                  const SizedBox(height: 3),
                  Text(
                    '$preview.mp4\n$imgPreview.jpg（图集多张自动补序号）',
                    style: const TextStyle(
                        fontSize: 12, color: C.infoText, height: 1.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              setState(() => _ctrl.text = kDefaultNameTemplate),
          child: const Text('默认'),
        ),
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _ctrl.text),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _PickChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PickChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? C.infoBg : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? C.primary : C.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: selected ? C.primary : C.text,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
