import 'package:flutter_test/flutter_test.dart';

import 'package:xhsdy_tool/models/media_item.dart';
import 'package:xhsdy_tool/models/naming.dart';
import 'package:xhsdy_tool/services/app_settings.dart';

void main() {
  final item = MediaItem(
    platform: 'douyin',
    id: '7300000000000000000',
    title: '来台州找华顶 #华顶带你游台州',
    author: '小水一号',
    createTimeMs: DateTime(2026, 11, 15, 2, 39, 27).millisecondsSinceEpoch,
    shareUrl: '',
  );

  setUp(() => currentNameTemplate = kDefaultNameTemplate);

  test('模板渲染：各占位符都能替换', () {
    expect(item.fileName(template: '{time}_{caption}'),
        '2026-11-15_02-39-27_来台州找华顶 华顶带你游台州');
    expect(item.fileName(template: '{date}'), '2026-11-15');
    expect(item.fileName(template: '{author}'), '小水一号');
    expect(item.fileName(template: '{platform}_{caption}'),
        '抖音_来台州找华顶 华顶带你游台州');
    expect(item.fileName(template: '{id}'), '7300000000000000000');
  });

  test('空文案回落到时间，不会留下多余分隔符', () {
    final empty = MediaItem(
      platform: 'xhs',
      id: 'x',
      title: '   #  ',
      author: '',
      createTimeMs: DateTime(2026, 1, 2, 3, 4, 5).millisecondsSinceEpoch,
      shareUrl: '',
    );
    expect(empty.fileName(template: '{time}_{caption}'), '2026-01-02_03-04-05');
    expect(empty.fileName(template: '{caption}'), '2026-01-02_03-04-05');
    expect(empty.fileName(template: '{author}_{caption}'),
        '2026-01-02_03-04-05');
  });

  test('未知占位符与非法字符被清掉', () {
    expect(item.fileName(template: '{unknown}_{caption}'),
        '来台州找华顶 华顶带你游台州');
    final bad = MediaItem(
      platform: 'douyin',
      id: '1',
      title: 'a/b:c*d?e"f<g>h|i',
      author: 'x',
      createTimeMs: 0,
      shareUrl: '',
    );
    expect(bad.fileName(template: '{caption}').contains(RegExp(r'[\\/:*?"<>|]')),
        isFalse);
  });

  test('图集序号：无 {index} 时自动补 _1 _2，有 {index} 时按模板', () {
    currentNameTemplate = '{time}_{caption}';
    expect(item.imageName(1, 3).endsWith('_1'), isTrue);
    expect(item.imageName(3, 3).endsWith('_3'), isTrue);
    expect(item.imageName(1, 1), item.fileName());
    expect(item.imageFileName(0, 3), item.imageName(1, 3));

    currentNameTemplate = '{date}_{index}';
    expect(item.imageName(1, 3), '2026-11-15_1');
    expect(item.imageName(2, 3), '2026-11-15_2');
  });

  test('模板规范化与目录规范化', () {
    expect(normalizeTemplate('   '), kDefaultNameTemplate);
    expect(normalizeTemplate(' {caption} '), '{caption}');

    expect(AppSettings.normalizeSubDir(''), '');
    expect(AppSettings.normalizeSubDir('Download'), '');
    expect(AppSettings.normalizeSubDir('Download/下载器'), '下载器');
    expect(AppSettings.normalizeSubDir('抖音/视频'), '抖音/视频');
    expect(AppSettings.normalizeSubDir('  /a//b/  '), 'a/b');
    expect(AppSettings.normalizeSubDir('..'), '');
    expect(AppSettings.normalizeSubDir(r'抖音\视频'), '抖音/视频');
    expect(AppSettings.normalizeSubDir('a/b/c/d'), 'a/b/c');
  });
}
