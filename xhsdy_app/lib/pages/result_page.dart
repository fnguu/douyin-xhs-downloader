import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/media_item.dart';
import '../services/downloader.dart';
import '../theme.dart';

class ResultPage extends StatefulWidget {
  final MediaItem item;
  const ResultPage({super.key, required this.item});

  @override
  State<ResultPage> createState() => _ResultPageState();
}

class _ResultPageState extends State<ResultPage> {
  int _sel = 0;
  final Set<int> _saving = {};

  MediaItem get item => widget.item;

  @override
  void initState() {
    super.initState();
    final idx = item.videos.indexWhere((v) => v.isOrigin);
    _sel = idx >= 0 ? idx : 0;
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _copy(String text, [String label = '已复制']) async {
    await Clipboard.setData(ClipboardData(text: text));
    _toast(label);
  }

  Future<T?> _withProgress<T>(
    String label,
    Future<T> Function(ValueNotifier<double> p, void Function(String) setLabel)
        run, {
    String Function(T value)? onSuccess,
  }) async {
    final notifier = ValueNotifier<double>(0);
    final labelNotifier = ValueNotifier<String>(label);
    var open = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _ProgressDialog(label: labelNotifier, value: notifier),
    ).then((_) => open = false);
    try {
      final r = await run(notifier, (s) => labelNotifier.value = s);
      if (mounted && open) {
        Navigator.of(context, rootNavigator: true).pop();
        open = false;
      }
      if (onSuccess != null) _toast(onSuccess(r));
      return r;
    } catch (e) {
      if (mounted && open) {
        Navigator.of(context, rootNavigator: true).pop();
        open = false;
      }
      _toast('保存失败：${e.toString().replaceFirst('Exception: ', '')}');
      return null;
    } finally {
      Future<void>.delayed(const Duration(milliseconds: 400), () {
        notifier.dispose();
        labelNotifier.dispose();
      });
    }
  }

  Future<void> _saveVideo() async {
    if (item.videos.isEmpty) return;
    final q = item.videos[_sel];
    await _withProgress<String>(
      '正在保存视频',
      (p, _) => Downloader.saveVideo(q.url, item.videoName(),
          onProgress: (v) => p.value = v),
      onSuccess: (name) => '已保存到 ${Downloader.saveDirName} · $name',
    );
  }

  /// 单张图片保存
  Future<void> _saveOne(int i) async {
    if (item.images.isEmpty || _saving.contains(i)) return;
    setState(() => _saving.add(i));
    final total = item.images.length;
    try {
      await _withProgress<String>(
        '正在保存第 ${i + 1} 张',
        (p, _) => Downloader.saveImage(
          item.images[i].url,
          item.imageName(i + 1, total),
          onProgress: (v) => p.value = v,
        ),
        onSuccess: (name) => '第 ${i + 1} 张已保存到 ${Downloader.saveDirName} · $name',
      );
    } finally {
      if (mounted) setState(() => _saving.remove(i));
    }
  }

  /// 批量保存全部图片
  Future<void> _saveAll() async {
    final n = item.images.length;
    if (n == 0 || _saving.isNotEmpty) return;
    await _withProgress<String>(
      '正在保存 1/$n 张',
      (p, setLabel) async {
        for (var i = 0; i < n; i++) {
          setLabel('正在保存 ${i + 1}/$n 张');
          await Downloader.saveImage(
            item.images[i].url,
            item.imageName(i + 1, n),
            onProgress: (v) => p.value = (i + v) / n,
          );
        }
        return '$n';
      },
      onSuccess: (s) => '已保存 $s 张原图到 ${Downloader.saveDirName}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasVideo = item.videos.isNotEmpty;
    final hasImage = item.images.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(item.pageTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.link_rounded),
            tooltip: '复制分享链接',
            onPressed: () => _copy(item.shareUrl, '链接已复制'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 28),
        children: [
          if (hasVideo) _videoSection(),
          if (hasVideo && hasImage) const SizedBox(height: 18),
          if (hasImage) _imageSection(),
          const SizedBox(height: 14),
          _fileCard(),
        ],
      ),
    );
  }

  // ---------------- 视频 ----------------

  Widget _videoSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 3 / 4,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _netImage(item.cover),
                Container(color: Colors.black.withValues(alpha: .12)),
                Center(
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .9),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.play_arrow_rounded,
                        size: 32, color: C.text),
                  ),
                ),
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: _badge([
                    const Icon(Icons.videocam_rounded,
                        size: 12, color: Colors.white),
                    const SizedBox(width: 3),
                    const Text('视频',
                        style: TextStyle(color: Colors.white, fontSize: 11)),
                  ]),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text('选择清晰度保存',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: C.sub)),
        const SizedBox(height: 8),
        ...List.generate(item.videos.length, _qualityRow),
        const SizedBox(height: 10),
        _greenButton('保存视频', _saveVideo),
        const SizedBox(height: 10),
        _outlineButton('复制视频直链',
            () => _copy(item.videos[_sel].url, '视频直链已复制')),
      ],
    );
  }

  Widget _qualityRow(int i) {
    final q = item.videos[i];
    final active = i == _sel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _sel = i),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(
                  color: active ? const Color(0xFFEAF7EE) : Colors.white,
                  border: Border.all(
                      color: active ? C.green : C.line,
                      width: active ? 1.4 : 1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  q.display,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: active ? C.greenDark : C.text,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            height: 38,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                foregroundColor: C.greenDark,
                side: const BorderSide(color: C.green),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(7)),
                minimumSize: const Size(0, 38),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => _copy(q.url, '${q.label} 直链已复制'),
              child: const Text('复制', style: TextStyle(fontSize: 12.5)),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------- 图片 ----------------

  Widget _imageSection() {
    final n = item.images.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('图片 ($n)',
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(width: 6),
            const Text('每张可单独保存',
                style: TextStyle(fontSize: 11.5, color: C.sub)),
            const Spacer(),
            if (n > 1)
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF4A86E8),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: _saving.isEmpty ? _saveAll : null,
                icon: const Icon(Icons.download_for_offline_outlined, size: 18),
                label: const Text('全部保存', style: TextStyle(fontSize: 13)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ...List.generate(n, _imageCard),
        if (n > 1) ...[
          const SizedBox(height: 12),
          _blueButton(
            '批量下载 $n 张原图',
            _saving.isEmpty ? _saveAll : null,
          ),
        ],
      ],
    );
  }

  Widget _imageCard(int i) {
    final img = item.images[i];
    final total = item.images.length;
    final busy = _saving.contains(i);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: C.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => _openViewer(i),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 92,
                height: 122,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _thumb(img),
                    Positioned(
                      left: 5,
                      bottom: 5,
                      child: _badge([
                        Text('${i + 1}/$total',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 10.5)),
                      ]),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('图片 ${i + 1}',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: C.infoBg,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text('原图',
                          style: const TextStyle(
                              fontSize: 10,
                              color: C.primary,
                              fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text('${img.sizeText} · JPG',
                    style: const TextStyle(fontSize: 11.5, color: C.sub)),
                const SizedBox(height: 2),
                Text(
                  '${item.imageFileName(i, total)}.jpg',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: C.sub),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 36,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF4A86E8),
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: busy ? null : () => _saveOne(i),
                          child: busy
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white),
                                )
                              : const Text('保存这张',
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 36,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF4A86E8),
                          side: const BorderSide(color: Color(0xFFB9CFF5)),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                          minimumSize: const Size(0, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () =>
                            _copy(img.url, '第 ${i + 1} 张直链已复制'),
                        child: const Text('复制',
                            style: TextStyle(fontSize: 13)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openViewer(int index) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        backgroundColor: Colors.transparent,
        child: Stack(
          children: [
            InteractiveViewer(
              maxScale: 5,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(
                  item.images[index].url,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(40),
                    child: Icon(Icons.broken_image_outlined,
                        color: Colors.white70, size: 40),
                  ),
                  loadingBuilder: (_, child, p) => p == null
                      ? child
                      : const Padding(
                          padding: EdgeInsets.all(60),
                          child: Center(
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white)),
                        ),
                ),
              ),
            ),
            Positioned(
              right: 4,
              top: 4,
              child: IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- 通用 ----------------

  Widget _badge(List<Widget> children) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .62),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  /// 缩略图优先用小图直链，失败再退回原图（原图动辄 1~2MB）
  Widget _thumb(ImageAsset img) {
    final t = img.thumbUrl;
    if (t == null || t.isEmpty) {
      return _netImage(img.url, thumbWidth: 184);
    }
    return Image.network(
      t,
      fit: BoxFit.cover,
      cacheWidth: 184,
      errorBuilder: (_, __, ___) => _netImage(img.url, thumbWidth: 184),
      loadingBuilder: (_, child, p) {
        if (p == null) return child;
        return Container(
          color: const Color(0xFFF1F3F7),
          child: const Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        );
      },
    );
  }

  Widget _netImage(String? url, {int? thumbWidth}) {
    if (url == null || url.isEmpty) {
      return Container(
        color: const Color(0xFFEDEFF4),
        child: const Center(
          child: Icon(Icons.image_outlined, color: C.sub, size: 26),
        ),
      );
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      cacheWidth: thumbWidth,
      errorBuilder: (_, __, ___) => Container(
        color: const Color(0xFFEDEFF4),
        child: const Center(
          child: Icon(Icons.broken_image_outlined, color: C.sub, size: 26),
        ),
      ),
      loadingBuilder: (_, child, p) {
        if (p == null) return child;
        return Container(
          color: const Color(0xFFF1F3F7),
          child: const Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        );
      },
    );
  }

  Widget _greenButton(String text, VoidCallback onTap) {
    return SizedBox(
      height: 46,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: C.green,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        onPressed: onTap,
        child: Text(text,
            style:
                const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _blueButton(String text, VoidCallback? onTap) {
    return SizedBox(
      height: 46,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF4A86E8),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        onPressed: onTap,
        child: Text(text,
            style:
                const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _outlineButton(String text, VoidCallback onTap) {
    return SizedBox(
      height: 46,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: C.greenDark,
          side: const BorderSide(color: C.green),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        onPressed: onTap,
        child: Text(text, style: const TextStyle(fontSize: 15)),
      ),
    );
  }

  Widget _fileCard() {
    final total = item.images.length;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: C.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: C.infoBg,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(item.platformName,
                    style: const TextStyle(
                        fontSize: 11,
                        color: C.primary,
                        fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.author.isEmpty ? '未知作者' : item.author,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(fmtDate(item.createTimeMs),
                  style: const TextStyle(fontSize: 11.5, color: C.sub)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            item.title.isEmpty ? '（无文案）' : item.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, height: 1.5, color: C.text),
          ),
          const SizedBox(height: 8),
          _fileRow(
            '文件名',
            total > 1
                ? '${item.imageName(1, total)} … ${item.imageName(total, total)}.jpg'
                : (item.videos.isNotEmpty
                    ? '${item.videoName()}.mp4'
                    : '${item.imageName(1, 1)}.jpg'),
          ),
          const SizedBox(height: 3),
          _fileRow('保存位置', Downloader.saveDirName),
        ],
      ),
    );
  }

  Widget _fileRow(String label, String value) {
    return Row(
      children: [
        Text(label, style: const TextStyle(fontSize: 11.5, color: C.sub)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: C.primary),
          ),
        ),
      ],
    );
  }
}

class _ProgressDialog extends StatelessWidget {
  final ValueNotifier<String> label;
  final ValueNotifier<double> value;
  const _ProgressDialog({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      content: ValueListenableBuilder<double>(
        valueListenable: value,
        builder: (_, v, __) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder<String>(
              valueListenable: label,
              builder: (_, l, ___) =>
                  Text(l, style: const TextStyle(fontSize: 14)),
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: v <= 0 ? null : v,
                minHeight: 6,
                backgroundColor: C.line,
              ),
            ),
            const SizedBox(height: 8),
            Text('${(v * 100).clamp(0, 100).toStringAsFixed(0)}%',
                style: const TextStyle(fontSize: 12, color: C.sub)),
          ],
        ),
      ),
    );
  }
}
