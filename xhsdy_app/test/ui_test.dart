import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xhsdy_tool/main.dart';
import 'package:xhsdy_tool/models/media_item.dart';
import 'package:xhsdy_tool/pages/result_page.dart';

void main() {
  testWidgets('首页与底部导航可正常构建', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const HiviApp());
    await tester.pumpAndSettle();

    expect(find.text('下载器'), findsOneWidget);
    expect(find.text('解析'), findsOneWidget);
    expect(find.text('功能特点'), findsOneWidget);

    // 切到「历史」
    await tester.tap(find.text('历史'));
    await tester.pumpAndSettle();
    expect(find.text('历史记录'), findsOneWidget);

    // 切到「工具」
    await tester.tap(find.text('工具'));
    await tester.pumpAndSettle();
    expect(find.text('命名规则'), findsOneWidget);

    // 切到「设置」
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(find.text('保存目录'), findsOneWidget);
    expect(find.text('Download 文件夹'), findsOneWidget);
  });

  testWidgets('结果页展示清晰度与文件名', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final item = MediaItem(
      platform: 'douyin',
      id: '1',
      title: '天狼星',
      author: '测试作者',
      createTimeMs: 1763158767000,
      shareUrl: 'https://v.douyin.com/x/',
      videos: const [
        MediaQuality(
            label: '原画', url: 'https://a/1', bytes: 43310190, isOrigin: true),
        MediaQuality(label: '1080p', url: 'https://a/2', bytes: 1366834),
      ],
      images: const [ImageAsset(url: 'https://a/i1', width: 2160, height: 3240)],
      cover: 'https://a/c',
    );

    await tester.pumpWidget(MaterialApp(home: ResultPage(item: item)));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('视频 (1) · 图 (1)'), findsOneWidget);
    expect(find.text('选择清晰度保存'), findsOneWidget);
    expect(find.text('原画 41.30 MB'), findsOneWidget);
    expect(find.text('保存视频'), findsOneWidget);

    // 图片区块与文件卡在下方，滚动后再断言
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('保存这张'), 300,
        scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(find.text('图片 (1)'), findsOneWidget);
    expect(find.text('保存这张'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.textContaining('_天狼星.mp4'),
      300,
      scrollable: scrollable,
    );
    expect(find.textContaining('_天狼星.mp4'), findsOneWidget);
  });

  testWidgets('图集逐张展示并支持批量下载', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final item = MediaItem(
      platform: 'douyin',
      id: '2',
      title: '不一样的短发女生',
      author: '直接叫小可',
      createTimeMs: 1790755200000,
      shareUrl: 'https://v.douyin.com/y/',
      images: const [
        ImageAsset(url: 'https://a/i1'),
        ImageAsset(url: 'https://a/i2'),
        ImageAsset(url: 'https://a/i3'),
      ],
    );

    await tester.pumpWidget(MaterialApp(home: ResultPage(item: item)));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('图集 (3)'), findsOneWidget);
    // 三张图各自一块，各自带「保存这张」
    expect(find.text('保存这张'), findsNWidgets(3));
    expect(find.text('图片 1'), findsOneWidget);
    expect(find.text('图片 2'), findsOneWidget);
    expect(find.text('图片 3'), findsOneWidget);
    expect(find.text('全部保存'), findsOneWidget);
    expect(find.text('批量下载 3 张原图'), findsOneWidget);
    // 图集没有视频区块
    expect(find.text('保存视频'), findsNothing);
    // 文件名按序号展开（文件卡在最下方，形如 xxx_1 … xxx_3.jpg）
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('不一样的短发女生_1 … '), findsOneWidget);
  });
}
