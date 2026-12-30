import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xhsdy_tool/main.dart';
import 'package:xhsdy_tool/models/media_item.dart';
import 'package:xhsdy_tool/models/naming.dart';
import 'package:xhsdy_tool/services/app_settings.dart';
import 'package:xhsdy_tool/services/history_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    currentNameTemplate = kDefaultNameTemplate;
    await AppSettings.setSubDir('');
    await HistoryStore.clear();
  });

  Future<void> openSettings(WidgetTester tester) async {
    await tester.pumpWidget(const HiviApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
  }

  testWidgets('文件命名可改成自定义模板', (tester) async {
    await openSettings(tester);

    expect(find.text('上传时间_文案'), findsOneWidget);

    await tester.tap(find.text('文件命名'));
    await tester.pumpAndSettle();
    expect(find.text('命名模板'), findsOneWidget);

    // 点预设「仅文案」→ 预览跟着变
    await tester.tap(find.text('仅文案'));
    await tester.pumpAndSettle();
    expect(find.textContaining('来台州找华顶'), findsWidgets);

    // 手动输入带 {author} 的模板
    await tester.enterText(find.byType(TextField), '{author}-{caption}');
    await tester.pumpAndSettle();
    expect(find.textContaining('小水一号-来台州找华顶'), findsWidgets);

    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(AppSettings.nameTemplate, '{author}-{caption}');
    // 设置页的展示值同步更新
    expect(find.text('{author}-{caption}'), findsOneWidget);
  });

  testWidgets('占位符可插入光标处', (tester) async {
    await openSettings(tester);
    await tester.tap(find.text('文件命名'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '{date}');
    await tester.pumpAndSettle();
    await tester.tap(find.text('{author}'));
    await tester.pumpAndSettle();

    final ctrl = tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(ctrl.text.endsWith('{author}'), isTrue);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(AppSettings.nameTemplate, kDefaultNameTemplate);
  });

  testWidgets('保存目录可自定义子目录', (tester) async {
    await openSettings(tester);

    expect(find.text('Download 文件夹'), findsOneWidget);

    await tester.tap(find.text('保存目录'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '抖音');
    await tester.pumpAndSettle();
    // 预览实时显示最终路径
    expect(find.textContaining('将保存到：Download/抖音'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(AppSettings.subDir, '抖音');
    expect(AppSettings.dirDisplay, 'Download/抖音');
    expect(find.text('Download/抖音'), findsOneWidget);
  });

  testWidgets('清空解析历史需要二次确认', (tester) async {
    await HistoryStore.add(MediaItem(
      platform: 'douyin',
      id: '1',
      title: '天狼星',
      author: 'a',
      createTimeMs: 1763158767000,
      shareUrl: 'u',
    ));
    await openSettings(tester);

    // 第一次点「清空」只弹确认框
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(find.text('清空解析历史？'), findsOneWidget);
    expect(find.textContaining('1 条解析记录'), findsOneWidget);

    // 取消后记录还在
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect((await HistoryStore.load()).length, 1);

    // 确认后才真的清空
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '清空'));
    await tester.pumpAndSettle();
    expect(await HistoryStore.load(), isEmpty);
  });
}
