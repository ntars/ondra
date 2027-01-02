import 'package:ondra/app/platform_actions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart' show MethodCall, StandardMethodCodec;
import 'package:ondra/app/i18n.dart';
import 'package:ondra/app/keychain.dart';
import 'package:ondra/app/ondra_app.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/console_sheet.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/chassis.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/shell_state.dart';

import 'support/form_factor.dart';

/// 设置面板里那颗主题三段控件的回归守卫。
///
/// 它的宽度是按文字现量的（三格不等宽），一旦量宽 / 排版错位，最直接的
/// 症状就是某格文字被裁或整行溢出——这两种在 pump 里都会抛异常。
/// 设备像素比取 2：发丝边与 0.5 宽描边只在视网膜屏上才会走到真实分支。
void main() {
  setUp(() {
    // 设置面板一打开就查钥匙串里有没有 QQ 密钥。真查要起 `security` 子进程，
    // 在 widget 测试的 fake_async 时钟里走不完，树销毁后会被判
    // 「Timer is still pending」。这一条测的是排版，不测钥匙串。
    Keychain.existsProbe = (_) async => false;
    // 平台行为层会真的写 launchd 登录项、起 caffeinate 子进程。
    // 测试跑一遍就在用户机器上留下一个开机启动项，比测试失败糟糕得多。
    PlatformActions.probe = const PlatformActionsProbe();
  });

  testWidgets('macOS 菜单可以打开设置并配置模型 API', (tester) async {
    tester.view.physicalSize = const Size(2400, 1560);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const OndraApp());
    await tester.pump(const Duration(milliseconds: 900));
    final messenger = tester.binding.defaultBinaryMessenger;
    await messenger.handlePlatformMessage(
      'ondra/window',
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('openSettings'),
      ),
      null,
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('模型连接'));
    await tester.pump();
    await tester.tap(find.text('配置'));
    await tester.pumpAndSettle();
    expect(find.text('API 基础地址'), findsOneWidget);
    expect(find.text('API Key'), findsOneWidget);
    expect(find.text('测试连接'), findsOneWidget);
  }, variant: desktopFormFactor);

  testWidgets('设置 → 主题三段控件可渲染、不溢出', (tester) async {
    tester.view.physicalSize = const Size(2400, 1560);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const OndraApp());
    await tester.pump(const Duration(milliseconds: 900));

    final st = ShellScope.of(tester.element(find.byType(OndraChassis)));
    st.settingsOpen = true;
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    expect(find.text('浅色'), findsOneWidget);
    expect(find.text('深色'), findsOneWidget);
    expect(find.text('跟随系统'), findsOneWidget);
  }, variant: desktopFormFactor);

  testWidgets('切到英文后，设置面板与侧栏文案真的变了', (tester) async {
    // 这条测的是整条链路：设置项 → `_applyPlatformAction` → 装语言包 →
    // 应用根那一层的 `Listenable.merge` 重建 → 各页面 `t()` 拿到新译文。
    // 任何一环没接上，界面都会「切了没反应」而不报错，所以只能靠渲染结果验。
    tester.view.physicalSize = const Size(2400, 1560);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    addTearDown(() => OndraI18n.instance.load('zh'));

    await tester.pumpWidget(const OndraApp());
    await tester.pump(const Duration(milliseconds: 900));

    // 先确认当前是中文。侧栏与页面标题都会写这四个字，所以是多个。
    expect(find.text('状态面板'), findsWidgets);

    // en.json 超过 50 KB 时 loadString 会走 isolate；widget 测试的
    // fake async 里必须放进 runAsync，等真实事件循环把结果送回来。
    await tester.runAsync(() => OndraI18n.instance.load('en'));
    await tester.pump(const Duration(milliseconds: 400));

    // 侧栏：分组标题与模块名都翻了。
    // `Chat` 是侧栏第一项，`Status` 是右栏表头——两处各自接上语言包，
    // 因为聊天搬到中栏之后，这两块已经是两个不同的部件。
    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('Status'), findsOneWidget);
    expect(find.text('Ondra Life'), findsOneWidget);
    expect(find.text('状态面板'), findsNothing);

    // 设置面板里的章节标题与开关名。
    final st = ShellScope.of(tester.element(find.byType(OndraChassis)));
    st.settingsOpen = true;
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Launch at login'), findsOneWidget);
    // 三档主题的选项也翻了。
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('深色'), findsNothing);
  }, variant: desktopFormFactor);

  testWidgets('人设页只保留可设置的关系身份和界面昵称', (tester) async {
    tester.view.physicalSize = const Size(2400, 1560);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const OndraApp());
    await tester.pump(const Duration(milliseconds: 900));

    final st = ShellScope.of(tester.element(find.byType(OndraChassis)));
    st.settingsPane = ShellPane.persona;
    st.settingsOpen = true;
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    expect(find.text('人设包'), findsOneWidget);
    expect(find.text('外观'), findsNothing);
    await tester.pumpAndSettle();
    final settings = find.byType(ConsoleSheet);
    Finder inSettings(String name) =>
        find.descendant(of: settings, matching: find.text(name));
    expect(inSettings('关系身份'), findsOneWidget);
    expect(inSettings('我的界面昵称'), findsOneWidget);
    expect(inSettings('回车发送'), findsOneWidget);
    expect(inSettings('关掉后用 ⌘/Ctrl Enter 发送，回车换行'), findsOneWidget);
    expect(inSettings('繁忙时的发送行为'), findsNothing);
    expect(inSettings('相处进展'), findsNothing);
    expect(inSettings('日常互动'), findsNothing);
    expect(inSettings('自主回忆'), findsOneWidget);
    expect(inSettings('仅记忆'), findsOneWidget);
    expect(inSettings('不补查'), findsOneWidget);
    expect(inSettings('含原话'), findsNothing);
    await tester.tap(inSettings('我的界面昵称'));
    await tester.pumpAndSettle();
    expect(find.text('保存昵称'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: desktopFormFactor);
}
