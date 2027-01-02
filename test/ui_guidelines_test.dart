import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/app/avatar.dart';
import 'package:ondra/app/demo_flag.dart';
import 'package:ondra/design/dialog.dart';
import 'package:ondra/design/primitives.dart';
import 'package:ondra/design/theme.dart';
import 'package:ondra/design/tokens.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_page.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_body.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-logs/ui/log_page.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-logs/ui/log_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/settings_client.dart';

import 'support/form_factor.dart';

class _LogSettings extends SettingsClient {
  @override
  String choice(String key) =>
      key == 'logs.usageDetail' ? 'detailed' : super.choice(key);

  @override
  Future<bool> set(String key, Object? value) async {
    notifyListeners();
    return true;
  }
}

/// 老板 20 条 UI 清单里可自动验证的部分：视觉规范、交互区域、
/// 单层弹窗、骨架屏与滚动稳定性。
void main() {
  testWidgets('空态图标底板不用渐变', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ondraTheme(Brightness.light),
        home: const Scaffold(
          body: OndraEmptyState(icon: Icons.inbox, title: '还没有内容'),
        ),
      ),
    );
    final containers = tester.widgetList<Container>(
      find.descendant(
        of: find.byType(OndraEmptyState),
        matching: find.byType(Container),
      ),
    );
    for (final c in containers) {
      final decoration = c.decoration;
      if (decoration is BoxDecoration) {
        expect(decoration.gradient, isNull);
      }
    }
  });

  testWidgets('设置行说明使用统一的 12 号字号', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ondraTheme(Brightness.light),
        home: const Scaffold(
          body: OndraSettingRow(title: '主题', desc: '跟随系统外观自动切换'),
        ),
      ),
    );
    final text = tester.widget<Text>(find.text('跟随系统外观自动切换'));
    expect(text.style?.fontSize, OndraType.meta);
    expect(OndraType.meta, 12);
  }, variant: desktopFormFactor);

  testWidgets('滚动条叠加在内容上，出现前后正文宽度不变', (tester) async {
    Future<Rect> probeRect({required bool showBar}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                height: 120,
                child: OndraScroll(
                  showBar: showBar,
                  thumbVisibility: showBar,
                  child: Column(
                    children: [
                      for (var i = 0; i < 20; i++)
                        SizedBox(
                          key: i == 0 ? const ValueKey('probe') : null,
                          height: 30,
                          child: Text('第 $i 行'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return tester.getRect(find.byKey(const ValueKey('probe')));
    }

    final withBar = await probeRect(showBar: true);
    final withoutBar = await probeRect(showBar: false);
    expect(withBar.left, withoutBar.left);
    expect(withBar.width, withoutBar.width);
  });

  testWidgets('状态胶囊只对离线异常加边框，在线是常态文本', (tester) async {
    Future<Container> pill(bool online) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ondraTheme(Brightness.light),
          home: Scaffold(body: StatusLivePill(online: online)),
        ),
      );
      return tester.widget<Container>(
        find.byKey(const ValueKey('status.live.pill')),
      );
    }

    expect((await pill(true)).decoration, isNull);
    expect((await pill(false)).decoration, isNotNull);
  });

  testWidgets('记忆页首次加载显示与星图同结构的骨架，不先闪空态', (tester) async {
    final original = memorySnapshotLoader;
    final pending = Completer<MemorySnapshot>();
    memorySnapshotLoader = () => pending.future;
    addTearDown(() => memorySnapshotLoader = original);
    await tester.pumpWidget(
      MaterialApp(
        theme: ondraTheme(Brightness.light),
        home: const Material(
          child: MemoryPage(refreshInterval: Duration(hours: 1)),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(OndraSkeleton), findsWidgets);
    expect(find.text('还没有记忆点'), findsNothing);
    pending.complete(const MemorySnapshot(facts: [], links: []));
    await tester.pump();
    await tester.pump();
    expect(find.byType(OndraSkeleton), findsNothing);
    expect(find.text('还没有记忆点'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: desktopFormFactor);

  testWidgets('长内容对话框把动作栏固定在可视区', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ondraTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => OndraDialog.show<void>(
                  context,
                  OndraDialog(
                    title: '日志全文',
                    content: Text(
                      List.generate(120, (i) => '第 $i 行').join('\n'),
                    ),
                    actions: const [OndraDialogButton(label: '关闭')],
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('关闭').hitTestable(), findsOneWidget);
    await tester.tap(find.text('关闭').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('日志全文'), findsNothing);
  });

  testWidgets('日志初始读取用同一套骨架，加载完成才显示空态', (tester) async {
    final settings = _LogSettings();
    addTearDown(settings.dispose);
    final pending = Completer<List<LogEntry>>();
    await tester.pumpWidget(
      MaterialApp(
        theme: ondraTheme(Brightness.light),
        home: Material(
          child: LogPage(
            kind: LogKind.system,
            settings: settings,
            loader: (kind, {int maxLines = 200}) => pending.future,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(OndraSkeleton), findsWidgets);
    pending.complete(const []);
    await tester.pump();
    await tester.pump();
    expect(find.byType(OndraSkeleton), findsNothing);
    expect(find.text('没有匹配的日志'), findsOneWidget);
  });

  testWidgets('图片在加载前就占好固定尺寸（头像）', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ondraTheme(Brightness.light),
        home: const Center(child: OndraAvatar(size: 44)),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byType(OndraAvatar)), const Size(44, 44));
  });

  test('界面源码不含 emoji、绿色常态标签或列表左侧装饰边框', () {
    final root = Directory.current;
    final uiDirs = [
      Directory('${root.path}/lib/plugins/ondra-core/ondra-ui'),
      Directory('${root.path}/lib/design'),
    ];
    final emoji = RegExp(
      r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]',
      unicode: true,
    );
    for (final dir in uiDirs) {
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final text = entity.readAsStringSync();
        expect(
          emoji.hasMatch(text),
          isFalse,
          reason: '${entity.path} 使用了 emoji，应换成同一套图标',
        );
        expect(
          text.contains('0xFF16A34A') ||
              text.contains('0xFF4ADE80') ||
              text.contains('Colors.green'),
          isFalse,
          reason: '${entity.path} 用绿色表示常态/成功；绿色只留给真实在线状态',
        );
      }
    }

    for (final rel in [
      'lib/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_history.dart',
      'lib/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_chain.dart',
    ]) {
      final text = File('${root.path}/$rel').readAsStringSync();
      expect(text.contains('Border(left:'), isFalse, reason: '$rel 还有列表左侧装饰边框');
    }
  });

  test('多余的发光/渐变已从星图、备份入口与发送键移除', () {
    final root = Directory.current;
    final memory = File(
      '${root.path}/lib/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_page.dart',
    ).readAsStringSync();
    expect(memory.contains('RadialGradient'), isFalse);

    final backup = File(
      '${root.path}/lib/plugins/ondra-core/ondra-ui/ondra-backup/ui/backup_page.dart',
    ).readAsStringSync();
    expect(backup.contains('TimelinePalette.glow'), isFalse);

    final rail = File(
      '${root.path}/lib/plugins/ondra-core/ondra-ui/ondra-chat/ui/ambient_rail.dart',
    ).readAsStringSync();
    expect(rail.contains('sendBlue.withValues(alpha: 0.28)'), isFalse);

    final browser = File(
      '${root.path}/lib/plugins/ondra-core/ondra-ui/ondra-browser/ui/browser_page.dart',
    ).readAsStringSync();
    expect(browser.contains('‹'), isFalse);
  });

  test('演示数据默认关闭，仅 Web 的 ?demo=1 才能打开', () {
    expect(demoMode, isFalse);
    final source = File('${Directory.current.path}/lib/app/demo_flag.dart')
        .readAsStringSync();
    expect(
      source,
      contains("kIsWeb && Uri.base.queryParameters['demo'] == '1'"),
    );
  });
}
