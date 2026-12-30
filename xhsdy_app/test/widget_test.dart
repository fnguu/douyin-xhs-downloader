import 'package:flutter_test/flutter_test.dart';

import 'package:xhsdy_tool/models/media_item.dart';
import 'package:xhsdy_tool/services/parser.dart';

void main() {
  test('命名规则：上传时间_文案', () {
    const ms = 1763158767000; // 2025-11-15 02:39:27 (UTC+8 参考值)
    final name = sanitizeCaption('天狼星 #测试 话题');
    expect(name.trim(), '天狼星 测试 话题');

    final item = MediaItem(
      platform: 'douyin',
      id: '1',
      title: '天狼星',
      author: 'a',
      createTimeMs: ms,
      shareUrl: 'u',
    );
    // yyyy-MM-dd_HH-mm-ss_文案
    expect(item.fileBaseName.contains('_天狼星'), isTrue);
    expect(RegExp(r'^\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}_天狼星$')
        .hasMatch(item.fileBaseName), isTrue);
  });

  test('从分享文案里抽链接', () {
    const text = '4.17 复制打开抖音，看看【小水一号的作品】 https://v.douyin.com/BAuQePf4ooM/ 05/31';
    expect(Parser.extractUrl(text), 'https://v.douyin.com/BAuQePf4ooM/');
    expect(Parser.isSupported('https://v.douyin.com/BAuQePf4ooM/'), isTrue);
    expect(Parser.isSupported('https://xhslink.cn/o/50uc1bj0X5u'), isTrue);
    expect(Parser.isSupported('https://example.com/a'), isFalse);
  });
}
