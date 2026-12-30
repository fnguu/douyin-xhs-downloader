import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'pages/history_page.dart';
import 'pages/home_page.dart';
import 'pages/settings_page.dart';
import 'package:path_provider/path_provider.dart';

import 'pages/tools_page.dart';
import 'services/app_log.dart';
import 'services/app_settings.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppLog.echo = kDebugMode;
  await AppLog.attachDirectory(await getApplicationDocumentsDirectory());
  AppLog.bootInfo();
  await AppSettings.load();

  // 任何未捕获异常都写进日志，方便事后定位
  FlutterError.onError = (details) {
    AppLog.e('flutter', details.exceptionAsString(),
        details.stack ?? StackTrace.current);
    if (kDebugMode) FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    AppLog.e('crash', '未捕获异常', error, stack);
    return true;
  };

  runApp(const HiviApp());
}

class HiviApp extends StatefulWidget {
  const HiviApp({super.key});

  @override
  State<HiviApp> createState() => _HiviAppState();
}

class _HiviAppState extends State<HiviApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 退到后台就落盘，避免崩溃丢日志
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(AppLog.flush());
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '下载器',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const Shell(),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _index = 0;
  final _historyKey = GlobalKey<HistoryPageState>();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          const HomePage(),
          HistoryPage(key: _historyKey),
          const ToolsPage(),
          const SettingsPage(),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: C.line)),
        ),
        child: SafeArea(
          top: false,
          child: NavigationBarTheme(
            data: NavigationBarThemeData(
              backgroundColor: Colors.white,
              indicatorColor: C.infoBg,
              labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
                    fontSize: 11,
                    fontWeight: s.contains(WidgetState.selected)
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: s.contains(WidgetState.selected) ? C.primary : C.sub,
                  )),
            ),
            child: NavigationBar(
              height: 62,
              elevation: 0,
              selectedIndex: _index,
              labelBehavior:
                  NavigationDestinationLabelBehavior.alwaysShow,
              onDestinationSelected: (i) {
                setState(() => _index = i);
                if (i == 1) _historyKey.currentState?.reload();
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded, color: C.primary),
                  label: '首页',
                ),
                NavigationDestination(
                  icon: Icon(Icons.history_outlined),
                  selectedIcon: Icon(Icons.history_rounded, color: C.primary),
                  label: '历史',
                ),
                NavigationDestination(
                  icon: Icon(Icons.handyman_outlined),
                  selectedIcon: Icon(Icons.handyman_rounded, color: C.primary),
                  label: '工具',
                ),
                NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings_rounded, color: C.primary),
                  label: '设置',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
