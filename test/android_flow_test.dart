import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/app/background_startup.dart';
import 'package:ondra/app/data_maintenance.dart';
import 'package:ondra/app/i18n.dart';
import 'package:ondra/app/keychain.dart';
import 'package:ondra/app/kernel_status.dart';
import 'package:ondra/app/ondra_app.dart';
import 'package:ondra/app/platform_actions.dart';
import 'package:ondra/app/prefs.dart';
import 'package:ondra/app/avatar.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/android_persona_switch.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_stub.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/relationship_reading.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_page.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/persona_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/android_settings_widgets.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/profile_config_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/settings_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_body.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_rail.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/chassis.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/registry.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/shell_state.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/android_navigation.dart';

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ondra-mobile-');
    setPrefHome(dir.path);
    final revisions = statusRevisions;
    statusRevisions = () => Stream.value((
      database: 0,
      memory: 0,
      emotion: 0,
      files: 0,
      sessions: 0,
      backups: 0,
    ));
    final originalMemory = memoryRevisions;
    memoryRevisions = statusRevisions;
    addTearDown(() {
      statusRevisions = revisions;
      memoryRevisions = originalMemory;
    });
    final previousProbe = Keychain.existsProbe;
    Keychain.existsProbe = (_) async => false;
    PlatformActions.probe = const PlatformActionsProbe();
    addTearDown(() {
      mobileStartupPending.value = false;
      PlatformActions.probe = null;
      Keychain.existsProbe = previousProbe;
      setPrefHome(null);
      dir.deleteSync(recursive: true);
    });
  });

  Future<ShellState> start(WidgetTester tester, {bool first = false}) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 32, bottom: 20);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    if (!first) writePref('onboardingDone', '1');
    await tester.pumpWidget(const OndraApp());
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();
    return ShellScope.of(tester.element(find.byType(OndraChassis)));
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 380));
    await tester.pump();
  }

  Future<void> choose(WidgetTester tester, String title, String option) async {
    final row = find.text(title);
    await Scrollable.ensureVisible(tester.element(row), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
    final choice = find.text(option);
    await tester.ensureVisible(choice);
    await tester.pumpAndSettle();
    await tester.tap(choice);
    await tester.pumpAndSettle();
  }

  final bar = find.byType(NavigationBar);
  Finder destination(String label) =>
      find.descendant(of: bar, matching: find.text(label));

  Future<void> openSection(
    WidgetTester tester,
    AndroidSettingsSection section,
  ) async {
    final link = find.descendant(
      of: find.byType(AndroidSettingsHome),
      matching: find.text(section.title),
    );
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回').hitTestable(), findsOneWidget);
    expect(destination('设置').hitTestable(), findsOneWidget);
  }

  testWidgets('冷启动不误发，横屏键盘、底栏、头像状态面板和历史返回保留草稿', (tester) async {
    final oldLoader = statusSnapshotLoader;
    statusSnapshotLoader = ({revision, previous}) async => StatusSnapshot.empty;
    addTearDown(() => statusSnapshotLoader = oldLoader);
    mobileStartupPending.value = true;
    final shell = await start(tester);
    // 冷启动等待时不应持续刷新画面，编辑器仍可接收草稿。
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 3),
    );
    expect(find.text('正在准备对话，可以先写草稿'), findsOneWidget);
    final input = find.byType(TextField);
    expect(find.byTooltip('打开导航'), findsNothing);
    final avatar = find.byTooltip('查看$ondraPersonaName的资料');
    final send = find.byTooltip('发送');
    expect(tester.getRect(avatar).top, greaterThanOrEqualTo(32));
    expect(tester.getSize(avatar).width, greaterThanOrEqualTo(48));
    expect(tester.getCenter(avatar).dx, closeTo(160, .5));
    expect(tester.getCenter(find.byTooltip('历史对话')).dx, lessThan(80));
    expect(tester.getCenter(find.byTooltip('新建对话')).dx, greaterThan(240));
    expect(tester.getRect(bar).bottom, closeTo(620, 1));
    expect(
      tester.getRect(send).bottom,
      lessThanOrEqualTo(tester.getRect(bar).top),
    );
    double previous = 0;
    for (final name in ['聊天', '状态', '插件', '设置']) {
      final label = destination(name);
      expect(label.hitTestable(), findsOneWidget);
      final x = tester.getCenter(label).dx;
      expect(x, greaterThan(previous));
      previous = x;
    }
    const draft = '先记下来\n等一下再发';
    await tester.enterText(input, draft);
    await tester.tap(send);
    await tester.pump();
    expect(chatClient.hasConversation, isFalse);
    expect(tester.widget<TextField>(input).controller!.text, draft);
    mobileStartupPending.value = false;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    tester.view.padding = const FakeViewPadding(top: 32);
    await tester.pump();
    expect(bar, findsNothing);
    expect(tester.getRect(send).bottom, lessThanOrEqualTo(360));
    tester.view.physicalSize = const Size(660, 320);
    tester.view.viewInsets = const FakeViewPadding(bottom: 175);
    tester.view.padding = const FakeViewPadding(top: 24, left: 28);
    await tester.pump();
    expect(tester.getRect(send).bottom, lessThanOrEqualTo(145));
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.viewInsets = const FakeViewPadding();
    tester.view.padding = const FakeViewPadding(top: 32, bottom: 20);
    await tester.pump();
    // 转盘点当前角色改为打开资料卡（未加载人设时只提示）；状态面板由底栏到达。
    await tester.tap(destination('状态'));
    await tester.pumpAndSettle();
    expect(shell.androidTab, AndroidTab.status);
    expect(tester.widget<NavigationBar>(bar).selectedIndex, 1);
    expect(input, findsNothing);
    final hiddenInput = find.byType(TextField, skipOffstage: false);
    expect(tester.widget<TextField>(hiddenInput).focusNode!.hasFocus, isFalse);
    final rail = find.byType(OndraStatusRail);
    Finder inPanel(String label) =>
        find.descendant(of: rail, matching: find.text(label));
    expect(inPanel('状态面板'), findsOneWidget);
    expect(inPanel('相处进展').hitTestable(), findsOneWidget);
    final usage = inPanel('对话用量');
    expect(usage.hitTestable(), findsNothing);
    expect(inPanel('人设管理'), findsNothing);
    expect(inPanel('模型连接'), findsNothing);
    // 启动干净时不再常驻「内核装配」空面板（只有降级项才显示）。
    expect(inPanel('内核装配'), findsNothing);
    await tester.ensureVisible(inPanel('监测源'));
    await tester.pumpAndSettle();
    expect(inPanel('监测源').hitTestable(), findsOneWidget);
    final lastReading = find.descendant(
      of: rail,
      matching: find.textContaining('缓存命中'),
    );
    await tester.ensureVisible(lastReading);
    await tester.pumpAndSettle();
    expect(usage.hitTestable(), findsOneWidget);
    expect(
      tester.getRect(usage).top,
      greaterThan(tester.getRect(find.byType(StatusBody)).bottom),
    );
    expect(
      tester.getRect(lastReading).bottom,
      lessThan(tester.getRect(bar).top),
    );
    expect(inPanel('状态面板').hitTestable(), findsOneWidget);
    await back(tester);
    expect(shell.androidTab, AndroidTab.chat);
    expect(find.text('对话用量'), findsNothing);
    await tester.tap(find.byTooltip('历史对话'));
    await tester.pump();
    expect(shell.activeId, 'history');
    expect(shell.mobilePageOpen, isTrue);
    await back(tester);
    expect(shell.mobilePageOpen, isFalse);
    expect(tester.widget<TextField>(input).controller!.text, draft);
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('状态首次按需读取，切走再回来复用在途查询、读数和滚动位置', (tester) async {
    final oldLoader = statusSnapshotLoader;
    final reads = <Completer<StatusSnapshot>>[];
    statusSnapshotLoader = ({revision, previous}) {
      final result = Completer<StatusSnapshot>();
      reads.add(result);
      return result.future;
    };
    addTearDown(() => statusSnapshotLoader = oldLoader);
    await start(tester);
    Future<void> go(String label) async {
      await tester.tap(destination(label));
      await tester.pumpAndSettle();
    }

    expect(reads, isEmpty);
    await go('状态');
    expect(find.text('正在读数'), findsWidgets);
    await go('插件');
    await go('状态');
    expect(reads, hasLength(1));
    reads.single.complete(StatusSnapshot.empty);
    await tester.pumpAndSettle();
    final last = find.text('对话用量');
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    final position = tester.getRect(last);
    await back(tester);
    await tester.tap(destination('状态'));
    await tester.pumpAndSettle();
    expect(reads, hasLength(1));
    expect(tester.getRect(last), position);

    await go('聊天');
    chatClient.resetUsage();
    await tester.pump();
    expect(reads, hasLength(1));
    await go('状态');
    expect(reads, hasLength(2));
    expect(find.text('正在读数'), findsNothing);
    expect(tester.getRect(last), position);
    await go('设置');
    await go('状态');
    expect(reads, hasLength(2));
    reads.last.complete(
      const StatusSnapshot(
        facts: 317,
        raws: 0,
        links: 0,
        archived: 0,
        rawsLastDay: 0,
        sessions: 0,
        plugins: 0,
        dbBytes: 0,
        backupCount: 0,
        backupBytes: 0,
        sources: [],
        metrics: [],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('317'), findsOneWidget);
    expect(tester.getRect(last), position);
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('推送模式下用量变化不查库，关系单独刷新，隐藏期间的变化回来再读', (tester) async {
    final oldLoader = statusSnapshotLoader;
    final oldRelationship = relationshipLoader;
    kernelStatus.setAvailable(true);
    addTearDown(() {
      statusSnapshotLoader = oldLoader;
      relationshipLoader = oldRelationship;
      kernelStatus.setAvailable(false);
    });
    var statusReads = 0;
    var relationshipReads = 0;
    statusSnapshotLoader = ({revision, previous}) async {
      statusReads++;
      return StatusSnapshot.empty;
    };
    relationshipLoader = () async {
      relationshipReads++;
      return null;
    };
    await start(tester);
    await tester.tap(destination('状态'));
    await tester.pumpAndSettle();
    final before = relationshipReads;
    expect(before, greaterThan(0));
    chatClient.resetUsage();
    kernelStatus.receive(['emotion']);
    await tester.pump(const Duration(milliseconds: 150));
    expect(relationshipReads, before);
    kernelStatus.receive(['relationship']);
    kernelStatus.receive(['relationship']);
    await tester.pump(const Duration(milliseconds: 150));
    expect(relationshipReads, before + 1);
    await tester.tap(destination('插件'));
    await tester.pumpAndSettle();
    kernelStatus.receive(['relationship']);
    await tester.pump(const Duration(milliseconds: 150));
    expect(relationshipReads, before + 1);
    await tester.tap(destination('状态'));
    await tester.pumpAndSettle();
    expect(relationshipReads, before + 2);
    expect(statusReads, 1);
  }, variant: android);

  testWidgets('状态按通知更新，空闲不重查，切到星图或后台取消订阅，回来只补一次', (tester) async {
    final oldLoader = statusSnapshotLoader;
    addTearDown(() => statusSnapshotLoader = oldLoader);
    var database = 1;
    var subscriptions = 0;
    StatusRevision current() => (
      database: database,
      memory: 0,
      emotion: 0,
      files: 0,
      sessions: 0,
      backups: 0,
    );
    late StreamController<StatusRevision> events;
    statusRevisions = () {
      subscriptions++;
      events = StreamController<StatusRevision>()..add(current());
      return events.stream;
    };
    final reads = <Completer<StatusSnapshot>>[];
    final versions = <int>[];
    statusSnapshotLoader = ({revision, previous}) {
      versions.add(revision!.database!);
      final result = Completer<StatusSnapshot>();
      reads.add(result);
      return result.future;
    };
    await start(tester);
    expect(subscriptions, 0);
    await tester.tap(destination('状态'));
    await tester.pumpAndSettle();
    reads.single.complete(StatusSnapshot.empty);
    await tester.pumpAndSettle();
    expect(events.hasListener, isTrue);
    await tester.pump(const Duration(minutes: 1));
    expect(subscriptions, 1);
    expect(reads, hasLength(1));

    database++;
    events.add(current());
    await tester.pump();
    expect(reads, hasLength(2));
    expect(find.text('正在读数'), findsNothing);
    for (var i = 0; i < 3; i++) {
      database++;
      events.add(current());
    }
    await tester.pump();
    expect(reads, hasLength(2));
    reads.last.complete(StatusSnapshot.empty);
    await tester.pump();
    expect(reads, hasLength(3));
    expect(versions, [1, 2, 5]);
    reads.last.complete(StatusSnapshot.empty);
    await tester.pumpAndSettle();

    await tester.tap(find.text('记忆星图').hitTestable());
    await tester.pump();
    expect(events.hasListener, isFalse);
    database++;
    events.add(current());
    await tester.pump(const Duration(seconds: 4));
    expect(reads, hasLength(3));
    await back(tester);
    expect(subscriptions, 2);
    expect(events.hasListener, isTrue);
    expect(reads, hasLength(4));
    reads.last.complete(StatusSnapshot.empty);
    await tester.pumpAndSettle();

    final lifecycle = tester.binding.handleAppLifecycleStateChanged;
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.hidden);
    lifecycle(AppLifecycleState.paused);
    expect(events.hasListener, isFalse);
    database++;
    await tester.pump(const Duration(seconds: 4));
    expect(reads, hasLength(4));
    lifecycle(AppLifecycleState.hidden);
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.resumed);
    await tester.pump();
    expect(subscriptions, 3);
    expect(reads, hasLength(5));
    expect(versions, [1, 2, 5, 6, 7]);
    reads.last.complete(StatusSnapshot.empty);
    await tester.pumpAndSettle();
    await tester.tap(destination('聊天'));
    await tester.pumpAndSettle();
    expect(events.hasListener, isFalse);
    await tester.pump(const Duration(seconds: 3));
    expect(subscriptions, 3);
    expect(reads, hasLength(5));
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('常规手机一屏可达九项，帮助和英文搜索直达日志与存储', (tester) async {
    final shell = await start(tester);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await tester.tap(destination('设置'));
    await tester.pumpAndSettle();
    final home = find.byType(AndroidSettingsHome);
    for (final name in [
      '人设管理',
      '对话偏好',
      '模型连接',
      '记忆',
      '语音',
      '外观与语言',
      '通知',
      '隐私与安全',
      '数据与备份',
      '帮助与反馈',
    ]) {
      final item = find.descendant(of: home, matching: find.text(name));
      expect(item.hitTestable(), findsOneWidget, reason: name);
      expect(tester.getRect(item).bottom, lessThan(tester.getRect(bar).top));
    }
    await tester.tap(find.text('帮助与反馈'));
    await tester.pumpAndSettle();
    expect(find.text('备份还原'), findsNothing);
    expect(find.text('系统日志').hitTestable(), findsOneWidget);
    await tester.tap(destination('聊天'));
    await tester.pumpAndSettle();
    await tester.tap(destination('设置'));
    await tester.pumpAndSettle();
    expect(find.text('系统日志').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    addTearDown(() => OndraI18n.instance.load('zh'));
    await tester.runAsync(() => OndraI18n.instance.load('en'));
    await tester.pumpAndSettle();
    expect(find.text('Data and backup').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Search settings'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'System Log');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AndroidSettingTile, 'System Log'));
    await tester.pumpAndSettle();
    expect(shell.settingsModule, 'log-system');
    expect(shell.settingsSection, isNull);
    await back(tester);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'System Log',
    );
    await tester.enterText(find.byType(TextField), 'cache');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AndroidSettingTile, 'Clear cache'));
    await tester.pumpAndSettle();
    expect(shell.settingsPane, ShellPane.storage);
    expect(shell.settingsSection, isNull);
    final clear = find.widgetWithText(AndroidSettingsGroup, 'Clear cache');
    final wipe = find.widgetWithText(AndroidSettingsGroup, 'Delete all data');
    expect(tester.getRect(clear).bottom, lessThan(tester.getRect(wipe).top));
    await tester.ensureVisible(wipe);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete all data'));
    await tester.pumpAndSettle();
    expect(find.text('Delete all data?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(shell.settingsPane, ShellPane.storage);
    await back(tester);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'cache',
    );
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('安卓设置按分组打开单页，左上角和系统返回都保留列表位置', (tester) async {
    final shell = await start(tester);
    await tester.tap(destination('设置'));
    await tester.pumpAndSettle();
    final home = find.byType(AndroidSettingsHome);
    Finder item(String label) =>
        find.descendant(of: home, matching: find.text(label));
    final avatar = find.descendant(
      of: home,
      matching: find.byType(OndraAvatar),
    );
    expect(avatar.hitTestable(), findsOneWidget);
    expect(item('人设管理').hitTestable(), findsOneWidget);
    const pages = {
      ShellPane.persona: '更换头像',
      ShellPane.modelApi: '自定义 API',
      ShellPane.conversation: '对话时间',
      ShellPane.memory: '记忆保留期',
      ShellPane.voice: '语速',
      ShellPane.general: '字号大小',
      ShellPane.notifications: '启用系统通知',
      ShellPane.privacy: '系统权限',
      ShellPane.storage: '清除缓存',
      ShellPane.feedback: '建议详情',
      ShellPane.about: '开源许可',
    };
    for (final entry in pages.entries) {
      final pane = entry.key;
      final parent = switch (pane) {
        ShellPane.storage => AndroidSettingsSection.data,
        ShellPane.feedback || ShellPane.about => AndroidSettingsSection.help,
        _ => null,
      };
      if (parent != null) {
        expect(item(pane.androidTitle), findsNothing);
        await openSection(tester, parent);
      }
      final link = pane == ShellPane.persona
          ? avatar
          : find.text(pane.androidTitle);
      await Scrollable.ensureVisible(tester.element(link), alignment: .5);
      await tester.pumpAndSettle();
      final position = tester.getRect(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(shell.settingsPane, pane);
      expect(find.text(pane.androidTitle).hitTestable(), findsOneWidget);
      expect(tester.widget<NavigationBar>(bar).selectedIndex, 3);
      for (final tab in AndroidTab.values) {
        expect(destination(tab.label).hitTestable(), findsOneWidget);
      }
      expect(find.byType(TabBar), findsNothing);
      expect(find.text('导入 Skill 文件夹'), findsNothing);
      expect(find.text('添加图片或视频'), findsNothing);
      // 原来并在一起的各组只能在自己的页面中出现。
      for (final label in pages.values) {
        expect(
          find.text(label),
          label == entry.value ? findsOneWidget : findsNothing,
          reason: pane.name,
        );
      }
      final returnButton = find.byTooltip('返回');
      final header = tester.getRect(returnButton);
      await Scrollable.ensureVisible(
        tester.element(find.text(entry.value)),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      expect(find.text(entry.value).hitTestable(), findsOneWidget);
      expect(tester.getRect(returnButton), header);
      if (pane == ShellPane.persona) {
        final scrolled = tester.getRect(find.text(entry.value));
        await tester.tap(destination('聊天'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('发送').hitTestable(), findsOneWidget);
        await tester.tap(destination('设置'));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.text(entry.value)), scrolled);
      }
      if (pane.index.isEven) {
        await tester.tap(returnButton);
        await tester.pumpAndSettle();
      } else {
        await back(tester);
      }
      expect(shell.settingsOpen, isFalse);
      expect(shell.androidTab, AndroidTab.settings);
      expect(destination('设置').hitTestable(), findsOneWidget);
      expect(tester.getRect(link), position, reason: pane.name);
      if (parent != null) {
        expect(shell.settingsSection, parent);
        await back(tester);
        expect(shell.settingsSection, isNull);
        expect(item(parent.title).hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull, reason: pane.name);
    }
    await back(tester);
    expect(shell.androidTab, AndroidTab.chat);
  }, variant: android);

  testWidgets('首次配置模型，键盘下可操作，系统返回只关闭当前一层', (tester) async {
    final shell = await start(tester, first: true);
    expect(find.text('欢迎使用空谷'), findsOneWidget);
    final setup = find.text('配置模型 API');
    await tester.ensureVisible(setup);
    await tester.tap(setup);
    await tester.pumpAndSettle();
    expect(readPref('onboardingDone'), '1');
    expect(shell.settingsPane, ShellPane.modelApi);
    expect(find.text('自定义 API'), findsOneWidget);
    final edit = find.text('配置');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.text('配置自定义 API'), findsOneWidget);
    final key = find.byWidgetPredicate((w) => w is TextField && w.obscureText);
    await tester.enterText(key, 'local-test-only');
    tester.view.viewInsets = const FakeViewPadding(bottom: 304);
    tester.view.padding = const FakeViewPadding(top: 32);
    await tester.pump();
    final save = find.text('保存并使用');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    expect(tester.getRect(bar).bottom, lessThanOrEqualTo(336));
    expect(
      tester.getRect(save).bottom,
      lessThanOrEqualTo(tester.getRect(bar).top),
    );
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('请填写完整的 HTTP 或 HTTPS API 基础地址。'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding();
    await back(tester);
    expect(find.text('配置自定义 API'), findsNothing);
    expect(shell.settingsOpen, isTrue);
    await back(tester);
    expect(shell.settingsOpen, isFalse);
    expect(shell.androidTab, AndroidTab.chat);
    await tester.tap(destination('设置'));
    await tester.pumpAndSettle();
    final appearance = find.text('外观与语言');
    await tester.ensureVisible(appearance);
    await tester.pumpAndSettle();
    await tester.tap(appearance);
    await tester.pumpAndSettle();
    expect(find.text('开机自启动'), findsNothing);
    expect(find.text('阻止系统空闲睡眠'), findsNothing);
    await tester.tap(find.text('主题'));
    await tester.pumpAndSettle();
    await back(tester);
    expect(shell.settingsOpen, isTrue);
    expect(shell.themeMode, ThemeMode.system);
    await choose(tester, '主题', '深色');
    expect(shell.themeMode, ThemeMode.dark);
    await back(tester);
    expect(shell.androidTab, AndroidTab.settings);
    expect(appearance.hitTestable(), findsOneWidget);
    await tester.tap(appearance);
    await tester.pumpAndSettle();
    expect(find.text('深色').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('窄屏大字时字号与语速仍在右侧，读数变短不改变加减键位置', (tester) async {
    final patch = File('${dir.path}/cordis.patch.yml')
      ..writeAsStringSync('- insert:\n    - id: ondra-tts\n      name: tts\n');
    debugProfileConfigFileOverride = patch.path;
    addTearDown(() => debugProfileConfigFileOverride = null);
    final shell = await start(tester);
    await tester.tap(destination('设置'));
    await tester.pumpAndSettle();

    Future<void> adjust(
      ShellPane pane,
      String title,
      String key,
      String unit,
    ) async {
      final link = find.text(pane.androidTitle);
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      await tester.tap(link);
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(AndroidSettingTile, title);
      await Scrollable.ensureVisible(tester.element(tile), alignment: .5);
      await tester.pumpAndSettle();
      final minus = find.descendant(
        of: tile,
        matching: find.byIcon(Icons.remove),
      );
      final plus = find.descendant(of: tile, matching: find.byIcon(Icons.add));
      final original = settingsClient.number(key);
      final label = tester.getRect(find.text(title));
      final left = tester.getCenter(minus);
      final right = tester.getCenter(plus);
      expect(left.dx, greaterThan(label.right));
      expect(right.dx, greaterThan(left.dx));
      expect(left.dy, closeTo(tester.getCenter(tile).dy, .5));
      expect(right.dy, closeTo(left.dy, .5));
      for (final button in [minus, plus]) {
        await tester.tap(button);
        await tester.pumpAndSettle();
        final value = button == minus ? original - 1 : original;
        expect(readPref('settings.$key'), '$value');
        final reading = tester.getCenter(find.text('$value$unit'));
        expect(reading.dx, closeTo((left.dx + right.dx) / 2, 1));
        expect(reading.dy, closeTo(left.dy, 1));
        expect(tester.getCenter(minus), left);
        expect(tester.getCenter(plus), right);
      }
      await back(tester);
      expect(shell.androidTab, AndroidTab.settings);
    }

    await adjust(ShellPane.general, '字号大小', 'general.fontSize', 'px');
    await adjust(ShellPane.voice, '语速', 'voice.rate', '%');
    expect(readProfileConfigField('tts', 'rate'), '0.0');
    settingsClient.markKernelApplied(
      settingsClient.captureKernelConfiguration(),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('窄屏大字体从底栏进入星图、插件、数据与日志并逐级返回', (tester) async {
    final oldLoader = statusSnapshotLoader;
    statusSnapshotLoader = ({revision, previous}) async => StatusSnapshot.empty;
    addTearDown(() => statusSnapshotLoader = oldLoader);
    final shell = await start(tester);
    await tester.enterText(find.byType(TextField), '待发送');
    Future<void> select(AndroidTab tab) async {
      await tester.tap(destination(tab.label));
      await tester.pumpAndSettle();
      expect(shell.androidTab, tab);
      expect(shell.mobilePageOpen, isFalse);
    }

    await select(AndroidTab.status);
    await tester.tap(find.text('记忆星图').hitTestable());
    await tester.pump();
    expect(shell.activeId, 'memory');
    expect(shell.mobilePageOpen, isTrue);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(shell.androidTab, AndroidTab.status);
    expect(find.text('相处进展').hitTestable(), findsOneWidget);
    expect(find.text('对话用量').hitTestable(), findsNothing);

    await select(AndroidTab.plugins);
    expect(find.text('插件扩展').hitTestable(), findsOneWidget);
    await select(AndroidTab.settings);
    for (final module in OndraRegistry.available) {
      if ([
        OndraRegistry.chatId,
        'history',
        'memory',
        'plugins',
      ].contains(module.id)) {
        continue;
      }
      final parent = ['backup', 'transfer'].contains(module.id)
          ? AndroidSettingsSection.data
          : AndroidSettingsSection.help;
      final link = find.text(module.label);
      expect(link, findsNothing);
      await openSection(tester, parent);
      await Scrollable.ensureVisible(tester.element(link), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(link);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(shell.mobilePageOpen, isTrue);
      expect(shell.activeId, module.id);
      expect(tester.takeException(), isNull, reason: module.id);
      if (module.id == 'backup') {
        shell.timelineOpen = true;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('备份现在').hitTestable(), findsOneWidget);
        expect(destination('设置').hitTestable(), findsOneWidget);
        await tester.tap(destination('聊天'));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('备份现在'), findsNothing);
        await tester.tap(destination('设置'));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('备份现在').hitTestable(), findsOneWidget);
        await back(tester);
        expect(shell.timelineOpen, isFalse);
        expect(shell.mobilePageOpen, isTrue);
      }
      await back(tester);
      expect(shell.androidTab, AndroidTab.settings);
      expect(shell.settingsSection, parent);
      expect(link.hitTestable(), findsOneWidget);
      await back(tester);
      expect(shell.settingsSection, isNull);
    }
    await openSection(tester, AndroidSettingsSection.help);
    await tester.ensureVisible(find.text('系统日志'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('系统日志'));
    await tester.pumpAndSettle();
    await select(AndroidTab.chat);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '待发送',
    );
    await tester.tap(find.byTooltip('历史对话'));
    await tester.pumpAndSettle();
    expect(shell.activeId, 'history');
    await tester.tap(destination('设置'));
    await tester.pumpAndSettle();
    expect(shell.activeId, 'log-system');
    expect(find.text('刷新日志').hitTestable(), findsOneWidget);
    await select(AndroidTab.settings);
    expect(shell.settingsSection, isNull);
    expect(find.text('系统日志'), findsNothing);
    expect(find.byTooltip('返回'), findsNothing);
    expect(find.text('帮助与反馈').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('在聊天里打字收起键盘后，设置和状态仍停在列表末尾', (tester) async {
    final oldLoader = statusSnapshotLoader;
    statusSnapshotLoader = ({revision, previous}) async => StatusSnapshot.empty;
    addTearDown(() => statusSnapshotLoader = oldLoader);
    await start(tester);
    const system = FakeViewPadding(top: 32, bottom: 20);
    tester.view.viewPadding = system;
    Future<void> go(String label) async {
      await tester.tap(destination(label));
      await tester.pumpAndSettle();
    }

    await go('状态');
    final usage = find.textContaining('缓存命中');
    await tester.ensureVisible(usage);
    await tester.pumpAndSettle();
    final usageRect = tester.getRect(usage);
    await go('设置');
    final lastLink = find.text('帮助与反馈');
    await tester.ensureVisible(lastLink);
    await tester.pumpAndSettle();
    final lastRect = tester.getRect(lastLink);
    await go('聊天');
    await tester.enterText(find.byType(TextField), '一段草稿');
    tester.view.padding = const FakeViewPadding(top: 32);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
    tester.view.viewInsets = const FakeViewPadding();
    tester.view.padding = system;
    await tester.pumpAndSettle();
    await go('设置');
    expect(tester.getRect(lastLink), lastRect);
    await go('状态');
    expect(tester.getRect(usage), usageRect);
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('搜索手机选项，切栏保留选择页，系统逐级返回，重按设置清除搜索回列表', (tester) async {
    final oldLoader = statusSnapshotLoader;
    statusSnapshotLoader = ({revision, previous}) async => StatusSnapshot.empty;
    addTearDown(() => statusSnapshotLoader = oldLoader);
    final shell = await start(tester);
    Future<void> tap(Finder item) async {
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap(destination('设置'));
    await tap(find.byTooltip('搜索设置'));
    final search = find.descendant(
      of: find.byType(AndroidSettingsHome),
      matching: find.byType(TextField),
    );
    await tester.enterText(search, '开机自启动');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的设置'), findsOneWidget);
    // 搜索结果跳过中间分组。无论是模块还是普通设置，返回都应还在搜索页。
    for (final label in ['系统日志', '备份还原', '问题反馈', '存储管理']) {
      await tester.enterText(search, label);
      await tester.pumpAndSettle();
      await tap(find.widgetWithText(AndroidSettingTile, label));
      expect(shell.settingsSection, isNull);
      expect(find.byTooltip('返回').hitTestable(), findsOneWidget);
      expect(find.text(label).hitTestable(), findsOneWidget);
      await back(tester);
      expect(tester.widget<TextField>(search).controller!.text, label);
    }
    await tester.enterText(search, '现实时间');
    await tester.pumpAndSettle();
    expect(find.text('对话时间').hitTestable(), findsOneWidget);
    expect(find.text('语音'), findsNothing);
    await tap(find.text('对话偏好'));
    await tester.ensureVisible(find.text('对话时间'));
    await tester.pumpAndSettle();
    await tap(find.text('对话时间'));
    expect(find.text('现实时间').hitTestable(), findsOneWidget);
    await tap(destination('状态'));
    await back(tester);
    expect(shell.androidTab, AndroidTab.chat);
    await tap(destination('设置'));
    expect(find.text('现实时间').hitTestable(), findsOneWidget);
    await back(tester);
    expect(find.text('对话偏好').hitTestable(), findsOneWidget);
    await back(tester);
    expect(tester.widget<TextField>(search).controller!.text, '现实时间');
    await tap(find.byTooltip('清除搜索'));
    await tester.enterText(search, '语速');
    await tester.pumpAndSettle();
    await tap(find.text('语音'));
    expect(find.byTooltip('提高语速'), findsOneWidget);
    await tap(destination('设置'));
    expect(shell.searchingSettings, isFalse);
    expect(find.byTooltip('搜索设置').hitTestable(), findsOneWidget);
    expect(find.text('人设管理').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('设置编辑器切到其他三栏后保留未保存的值，重按设置退出多层详情', (tester) async {
    final oldLoader = statusSnapshotLoader;
    statusSnapshotLoader = ({revision, previous}) async => StatusSnapshot.empty;
    addTearDown(() => statusSnapshotLoader = oldLoader);
    final shell = await start(tester);
    Future<void> tap(Finder item) async {
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap(destination('设置'));
    await tap(find.text('模型连接'));
    await tap(find.text('配置'));
    final secret = find.byWidgetPredicate(
      (w) => w is TextField && w.obscureText,
    );
    await tester.enterText(secret, 'unsaved-local-test');
    tester.view.physicalSize = const Size(660, 320);
    tester.view.viewInsets = const FakeViewPadding(bottom: 175);
    tester.view.padding = const FakeViewPadding(top: 24, left: 28);
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(secret), alignment: .5);
    await tester.pumpAndSettle();
    expect(tester.getRect(bar).bottom, lessThanOrEqualTo(145));
    expect(secret.hitTestable(), findsOneWidget);
    expect(find.byTooltip('返回').hitTestable(), findsOneWidget);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 304);
    tester.view.padding = const FakeViewPadding(top: 32);
    await tester.pumpAndSettle();
    for (final tab in [
      AndroidTab.chat,
      AndroidTab.status,
      AndroidTab.plugins,
    ]) {
      await tester.tap(destination(tab.label));
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();
      expect(shell.androidTab, tab);
      expect(secret, findsNothing);
      await tap(destination('设置'));
      expect(find.text('配置自定义 API').hitTestable(), findsOneWidget);
      expect(
        tester.widget<TextField>(secret).controller!.text,
        'unsaved-local-test',
      );
      final editor = find.descendant(
        of: secret,
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isFalse);
    }
    await tap(destination('设置'));
    expect(secret, findsNothing);
    expect(find.text('人设管理').hitTestable(), findsOneWidget);
    await tap(find.text('模型连接'));
    await tap(find.text('配置'));
    expect(tester.widget<TextField>(secret).controller!.text, isEmpty);
    await tap(find.byTooltip('返回'));
    expect(find.text('自定义 API').hitTestable(), findsOneWidget);
    await tap(find.byTooltip('返回'));
    expect(shell.androidTab, AndroidTab.settings);
    await openSection(tester, AndroidSettingsSection.help);
    final feedback = find.text('问题反馈');
    await tester.ensureVisible(feedback);
    await tester.pumpAndSettle();
    await tap(feedback);
    await tap(find.text('问题类型'));
    await tap(find.text('界面问题'));
    await tap(find.text('填写'));
    const note = '在设置页编辑了一段尚未保存的内容';
    await tester.enterText(find.byType(TextField), note);
    await tap(destination('插件'));
    await tap(destination('设置'));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      note,
    );
    await tester.ensureVisible(find.text('保存详情'));
    await tester.pumpAndSettle();
    await tap(find.text('保存详情'));
    expect(find.text('界面问题'), findsOneWidget);
    expect(find.text('修改'), findsOneWidget);
    expect(find.text('保存反馈'), findsOneWidget);
    await back(tester);
    expect(find.text('使用教程').hitTestable(), findsOneWidget);
    await tap(destination('设置'));
    expect(find.byTooltip('搜索设置').hitTestable(), findsOneWidget);
    expect(find.text('问题反馈'), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('手机输入法发送键生效，保留聊天草稿', (tester) async {
    final shell = await start(tester);
    final input = find.byType(TextField);
    expect(
      tester.widget<TextField>(input).textInputAction,
      TextInputAction.send,
    );
    await tester.enterText(input, '还在编辑');
    shell.settingsPane = ShellPane.conversation;
    shell.settingsOpen = true;
    await tester.pumpAndSettle();
    expect(find.textContaining('⌘'), findsNothing);
    expect(find.textContaining('Ctrl'), findsNothing);
    expect(find.text('回复时再发消息'), findsNothing);
    await tester.tap(find.text('输入法发送键'));
    await tester.pumpAndSettle();
    await back(tester);
    expect(
      tester.widget<TextField>(input).textInputAction,
      TextInputAction.newline,
    );
    expect(tester.widget<TextField>(input).controller!.text, '还在编辑');
    await settingsClient.set('dialog.enterSend', true);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(input).textInputAction,
      TextInputAction.send,
    );
    expect(settingsClient.restartRequired, isFalse);
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('安卓权限由系统管理，打不开时只显示短提示', (tester) async {
    final shell = await start(tester);
    shell.settingsPane = ShellPane.privacy;
    shell.settingsOpen = true;
    await tester.pumpAndSettle();
    expect(find.text('图片识别插件'), findsOneWidget);
    expect(find.text('允许读取屏幕'), findsNothing);
    expect(find.text('网页白名单'), findsOneWidget);
    const channel = MethodChannel('ondra/platform');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return calls.length == 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final permissions = find.text('系统权限');
    await Scrollable.ensureVisible(tester.element(permissions), alignment: .5);
    await tester.pumpAndSettle();
    final pos = tester.getRect(permissions);
    await tester.tap(permissions);
    await tester.pumpAndSettle();
    expect(calls, ['openAppSettings']);
    expect(find.text('屏幕录制'), findsNothing);
    final hint = find.textContaining('应用 → 空谷 → 权限');
    expect(hint, findsNothing);
    await tester.tap(permissions);
    await tester.pumpAndSettle();
    expect(hint, findsOneWidget);
    expect(tester.getRect(hint).bottom, lessThan(pos.top));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    expect(tester.getRect(permissions), pos);
    final browser = find.text('网页白名单');
    await tester.ensureVisible(browser);
    await tester.pumpAndSettle();
    await tester.tap(browser);
    await tester.pumpAndSettle();
    expect(find.text('只打开白名单里的站点'), findsOneWidget);
    await tester.tap(destination('聊天'));
    await tester.pumpAndSettle();
    expect(find.text('只打开白名单里的站点'), findsNothing);
    await tester.tap(destination('设置'));
    await tester.pumpAndSettle();
    expect(find.text('只打开白名单里的站点'), findsOneWidget);
    await back(tester);
    expect(shell.settingsPane, ShellPane.privacy);
    expect(browser.hitTestable(), findsOneWidget);
    await tester.tap(browser);
    await tester.pumpAndSettle();
    await tester.tap(destination('聊天'));
    await tester.pumpAndSettle();
    final shortcut = find.text('模型连接');
    await tester.ensureVisible(shortcut);
    await tester.pumpAndSettle();
    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    expect(find.text('自定义 API').hitTestable(), findsOneWidget);
    expect(destination('设置').hitTestable(), findsOneWidget);
    await back(tester);
    expect(shell.androidTab, AndroidTab.chat);
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('首次切换对话时间和重连确认都不移动对话偏好页', (tester) async {
    final patch = File('${dir.path}/cordis.patch.yml')
      ..writeAsStringSync(
        '- insert:\n'
        '    - id: ondra-prompt-inject\n'
        '      name: prompt-inject\n'
        '      config:\n'
        '        time-mode: story\n',
      );
    debugProfileConfigFileOverride = patch.path;
    addTearDown(() => debugProfileConfigFileOverride = null);
    final shell = await start(tester);
    shell.settingsPane = ShellPane.conversation;
    shell.settingsOpen = true;
    await tester.pumpAndSettle();
    final row = find.text('对话时间');
    await Scrollable.ensureVisible(tester.element(row), alignment: .5);
    await tester.pumpAndSettle();
    final initial = tester.getRect(row);
    final returnButton = find.byTooltip('返回');
    final header = tester.getRect(returnButton);
    expect(settingsClient.restartRequired, isFalse);
    await choose(tester, '对话时间', '剧情时间');
    expect(settingsClient.restartRequired, isFalse);
    await choose(tester, '对话时间', '现实时间');
    expect(readProfileConfigField('prompt-inject', 'time-mode'), 'real');
    expect(readPref('settings.dialog.timeMode'), 'real');
    expect(settingsClient.restartRequired, isTrue);
    expect(tester.getRect(row), initial);
    expect(tester.getRect(returnButton), header);
    final reconnect = find.text('重连生效');
    final notice = find.text('已保存，重连后生效');
    await tester.pump(const Duration(milliseconds: 350));
    expect(reconnect.hitTestable(), findsOneWidget);
    expect(
      tester.getRect(notice).top,
      greaterThan(tester.getRect(reconnect).bottom),
    );
    expect(tester.getRect(notice).bottom, lessThan(initial.top));
    expect(tester.getRect(row), initial);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(notice, findsNothing);
    expect(reconnect.hitTestable(), findsOneWidget);
    expect(tester.getRect(row), initial);

    // 等待内核时不允许第二次点击；失败后原位置可以重试。
    final resume = Completer<void>();
    final oldPause = dataMaintenance.pause;
    final oldResume = dataMaintenance.resume;
    dataMaintenance
      ..pause = () async {}
      ..resume = () => resume.future;
    addTearDown(() {
      dataMaintenance
        ..pause = oldPause
        ..resume = oldResume;
    });
    await tester.tap(reconnect);
    await tester.pumpAndSettle();
    expect(find.text('正在重连…'), findsOneWidget);
    expect(reconnect, findsNothing);
    expect(tester.getRect(row), initial);
    resume.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.text('正在重连…'), findsNothing);
    expect(find.text('重连失败，设置已保留'), findsOneWidget);
    expect(reconnect.hitTestable(), findsOneWidget);
    expect(tester.getRect(row), initial);
    settingsClient.markKernelApplied(
      settingsClient.captureKernelConfiguration(),
    );
    await tester.pumpAndSettle();
    expect(reconnect, findsNothing);
    expect(settingsClient.restartRequired, isFalse);
    expect(tester.getRect(row), initial);
    await choose(tester, '对话时间', '剧情时间');
    expect(readProfileConfigField('prompt-inject', 'time-mode'), 'story');
    expect(tester.getRect(row), initial);
    expect(notice, findsOneWidget);
    // 写配置失败时要保留详情和重试入口，新提示及时替换上一条。
    final saved = patch.readAsStringSync();
    patch.deleteSync();
    await choose(tester, '对话时间', '现实时间');
    expect(notice, findsNothing);
    expect(tester.getRect(row), initial);
    expect(find.byTooltip('未应用的设置').hitTestable(), findsOneWidget);
    expect(reconnect.hitTestable(), findsOneWidget);
    addTearDown(() => OndraI18n.instance.load('zh'));
    await tester.runAsync(() => OndraI18n.instance.load('en'));
    await tester.pumpAndSettle();
    expect(find.text('Keyboard send key'), findsOneWidget);
    expect(find.byTooltip('Back').hitTestable(), findsOneWidget);
    expect(find.text('Chat preferences'), findsOneWidget);
    expect(find.byTooltip('Unapplied settings').hitTestable(), findsOneWidget);
    expect(find.text('Reconnect').hitTestable(), findsOneWidget);
    final button = find.ancestor(
      of: find.text('Reconnect'),
      matching: find.byType(TextButton),
    );
    expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
    expect(
      tester.getRect(button).left,
      greaterThanOrEqualTo(
        tester.getRect(find.byTooltip('Unapplied settings')).right,
      ),
    );
    expect(tester.takeException(), isNull);
    await OndraI18n.instance.load('zh');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('未应用的设置'));
    await tester.pumpAndSettle();
    patch.writeAsStringSync(saved);
    await tester.tap(find.text('重试应用'));
    await tester.pumpAndSettle();
    expect(readProfileConfigField('prompt-inject', 'time-mode'), 'real');
    expect(find.byTooltip('未应用的设置'), findsNothing);
    expect(tester.getRect(row), initial);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    settingsClient.markKernelApplied(
      settingsClient.captureKernelConfiguration(),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(returnButton), header);
    expect(tester.takeException(), isNull);
  }, variant: android);

  const names = {'first': '第一位角色的长名字', 'second': '第二位', 'third': '第三位'};
  Future<void> setupPersonas(WidgetTester tester) async {
    // 测试包只放在内存里，不向用户目录导入 Skill。
    final bundle = {
      'assets/personas/index.json': jsonEncode({
        'packs': names.keys.toList(),
        'builtIn': names.keys.toList(),
        'default': 'first',
      }),
      for (final id in names.keys) ...{
        'assets/personas/$id/meta.json': jsonEncode({
          'slug': id,
          'name': names[id],
        }),
        'assets/personas/$id/SKILL.md': '# $id',
      },
    };
    final messenger = tester.binding.defaultBinaryMessenger;
    final config = File('${dir.path}/cordis.patch.yml')
      ..writeAsStringSync(
        '- insert:\n    - id: ondra-persona-loader\n      name: persona-loader\n      config:\n        active-persona: first\n',
      );
    debugProfileConfigFileOverride = config.path;
    addTearDown(() => debugProfileConfigFileOverride = null);
    messenger.setMockMessageHandler('flutter/assets', (data) async {
      final key = utf8.decode(
        data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      return ByteData.sublistView(utf8.encode(bundle[key]!));
    });
    try {
      await personaClient.load();
      if (personaClient.active.id != 'first') {
        await personaClient.switchTo('first');
      }
      personaClient.bindChat(personaClient.active.id);
      personaClient.markKernelApplied(personaClient.configurationRevision);
    } finally {
      messenger.setMockMessageHandler('flutter/assets', null);
      for (final key in bundle.keys) {
        rootBundle.evict(key);
      }
    }
    final oldPause = dataMaintenance.pause;
    final oldResume = dataMaintenance.resume;
    final oldClose = dataMaintenance.closeTransport;
    addTearDown(() {
      dataMaintenance
        ..pause = oldPause
        ..closeTransport = oldClose
        ..resume = oldResume;
    });
  }

  testWidgets('头像按固定顺序居中，点选和跨过多个角色滑动只切一次，草稿与状态跟随会话', (tester) async {
    await setupPersonas(tester);
    final resume = Completer<void>();
    var reconnects = 0;
    addTearDown(() {
      if (!resume.isCompleted) resume.complete();
    });
    dataMaintenance
      ..pause = () async {}
      ..resume = () async {
        reconnects++;
        await resume.future;
        personaClient.bindChat(personaClient.active.id);
        personaClient.markKernelApplied(personaClient.configurationRevision);
      };
    final oldLoader = statusSnapshotLoader;
    final secondStatus = Completer<StatusSnapshot>();
    statusSnapshotLoader = ({revision, previous}) async =>
        personaClient.chatPersona.id == 'first'
        ? StatusSnapshot.empty
        : await secondStatus.future;
    addTearDown(() => statusSnapshotLoader = oldLoader);
    await start(tester);
    await tester.tap(destination('状态'));
    await tester.pumpAndSettle();
    expect(find.text('正在读数'), findsNothing);
    await back(tester);
    final input = find.byType(TextField);
    String draft() => tester.widget<TextField>(input).controller!.text;
    Finder active(String id) => find.byTooltip('查看${names[id]}的资料');
    void expectCentered(String id) {
      final avatar = tester.getRect(active(id));
      final label = tester.getRect(find.text(names[id]!));
      expect(avatar.center.dx, closeTo(160, .5));
      expect(label.center.dx, closeTo(avatar.center.dx, .5));
      expect(label.top, greaterThanOrEqualTo(avatar.bottom));
    }

    expectCentered('first');
    final second = find.byTooltip('切换到第二位');
    expect(tester.getCenter(second).dx, greaterThan(160));
    await tester.enterText(input, '第一份');
    await tester.tap(second);
    await tester.pump();
    expect(
      readProfileConfigField('persona-loader', 'active-persona'),
      'second',
    );
    expect(personaClient.chatPersona.id, 'first');
    expect(androidPersonaSwitch.target?.id, 'second');
    await tester.pumpAndSettle();
    expect(find.text('切换到第二位…'), findsOneWidget);
    await tester.tapAt(tester.getCenter(second));
    await tester.tap(find.byTooltip('发送'));
    await tester.pump();
    expect(reconnects, 1);
    expect(chatClient.hasConversation, isFalse);
    expect(draft(), isEmpty);
    resume.complete();
    await tester.pumpAndSettle();
    expectCentered('second');
    expect(tester.getCenter(find.byTooltip('切换到第一位角色的长名字')).dx, lessThan(160));
    expect(tester.getCenter(find.byTooltip('切换到第三位')).dx, greaterThan(160));
    expect(draft(), isEmpty);
    // 点当前角色改为打开资料卡，关闭后再从底栏进入状态。
    await tester.tap(active('second'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('android-profile-card')), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('android-profile-card')), findsNothing);
    await tester.tap(destination('状态'));
    await tester.pumpAndSettle();
    expect(find.text('正在读数'), findsWidgets);
    secondStatus.complete(StatusSnapshot.empty);
    await tester.pumpAndSettle();
    expect(find.text('正在读数'), findsNothing);
    await back(tester);
    await tester.enterText(input, '另一份');
    await tester.tap(find.byTooltip('切换到第一位角色的长名字'));
    await tester.pumpAndSettle();
    expect(draft(), '第一份');
    await tester.tap(second);
    await tester.pumpAndSettle();
    expect(draft(), '另一份');
    expect(reconnects, 3);
    await tester.drag(active('second'), const Offset(68, 0));
    await tester.pumpAndSettle();
    expectCentered('first');
    expect(draft(), '第一份');
    expect(reconnects, 4);
    final swipe = await tester.startGesture(tester.getCenter(active('first')));
    // 第一段超过系统起拖阈值，之后再平移一个头像的间距。
    await swipe.moveBy(const Offset(-20, 0));
    await tester.pump(const Duration(milliseconds: 45));
    await swipe.moveBy(const Offset(-62, 0));
    await tester.pump();
    expect(find.text('第二位'), findsOneWidget);
    expect(reconnects, 4);
    await swipe.moveBy(const Offset(-62, 0));
    await tester.pump();
    expect(reconnects, 4);
    await swipe.up();
    await tester.pumpAndSettle();
    expectCentered('third');
    expect(reconnects, 5);
    expect(personaClient.chatPersona.id, 'third');
    expect(draft(), isEmpty);

    // 松手后回弹到原位置、或正在准备时拒绝切换，都不能打开状态或换错人。
    await tester.drag(active('third'), const Offset(22, 0));
    await tester.pumpAndSettle();
    mobileStartupPending.value = true;
    await tester.drag(active('third'), const Offset(75, 0));
    await tester.pumpAndSettle();
    expectCentered('third');
    expect(reconnects, 5);
    expect(destination('聊天').hitTestable(), findsOneWidget);
    mobileStartupPending.value = false;
    await tester.tap(second);
    await tester.pumpAndSettle();
    expectCentered('second');
    expect(reconnects, 6);
    expect(draft(), '另一份');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('重连中可反复点击和滑动，旧进程退出后只接通最后选择，未就绪不发送', (tester) async {
    await setupPersonas(tester);
    final histories = {
      for (final id in names.keys) id: MemoryChatHistoryStore(),
    };
    final transport = _SwitchTransport();
    chatClient.useTransport(transport);
    addTearDown(() => chatClient.useTransport(const UnavailableTransport()));
    Completer<void>? restoring;
    Future<void> bind() async {
      final id = personaClient.active.id;
      await restoring?.future;
      await chatClient.usePersonaHistory(histories[id], personaId: id);
      personaClient.bindChat(id);
    }

    await bind();
    dataMaintenance
      ..pause = (() => chatClient.pauseKernel(graceful: true))
      ..closeTransport = chatClient.closeTransport
      ..resume = () async {
        final revision = personaClient.configurationRevision;
        await bind();
        if (androidPersonaSwitch.superseded) return;
        await chatClient.resumeKernel();
        if (chatClient.connected) personaClient.markKernelApplied(revision);
      };
    final boot = chatClient.connect();
    final shell = await start(tester);
    final input = find.byType(TextField);
    String draft() => tester.widget<TextField>(input).controller!.text;
    Finder avatar(String id) => find.byKey(ValueKey(id));
    Future<void> tap(String id) async {
      await tester.tap(avatar(id));
      await tester.pumpAndSettle();
    }

    await tester.enterText(input, '甲的草稿');
    chatClient.attach(ChatAttachment.fromPath('甲的附件'));
    await tap('second');
    await boot;
    expect(transport.started, ['first', 'second']);
    expect(transport.cancelled, ['first']);
    expect(chatClient.connecting, isTrue);
    expect(draft(), isEmpty);
    expect(chatClient.attachments, isEmpty);
    await tester.enterText(input, '乙的草稿');
    chatClient.attach(ChatAttachment.fromPath('乙的附件'));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.tap(find.byTooltip('发送'));
    await tester.pump();
    expect(transport.sent, isEmpty);
    expect(draft(), '乙的草稿');

    // 退出期间又改两次主意。中途不应启动丙，也不应露出乙的附件。
    transport.exiting = Completer<void>();
    await tester.drag(avatar('second'), const Offset(-72, 0));
    await tester.pumpAndSettle();
    expect(find.text('切换到第三位…'), findsOneWidget);
    expect(transport.cancelled, ['first', 'second']);
    expect(chatClient.connecting, isFalse);
    expect(find.text('乙的附件'), findsNothing);
    expect(find.byTooltip('历史对话'), findsNothing);
    await tester.enterText(input, '丙的草稿');
    await tap('second');
    expect(draft(), '乙的草稿');
    await tap('first');
    expect(draft(), '甲的草稿');
    expect(transport.started, ['first', 'second']);
    expect(personaClient.chatPersona.id, 'second');
    transport.exiting!.complete();
    await tester.pumpAndSettle();
    expect(transport.started, ['first', 'second', 'first']);
    expect(chatClient.attachments.single.name, '甲的附件');
    expect(chatClient.offlineReason, isNull);

    // 已经保存、还在恢复历史时改选，跳过过时的连接。
    restoring = Completer<void>();
    await tap('second');
    expect(draft(), '乙的草稿');
    await tap('third');
    expect(draft(), '丙的草稿');
    restoring.complete();
    await tester.pumpAndSettle();
    expect(transport.started, ['first', 'second', 'first', 'third']);
    expect(transport.cancelled, ['first', 'second', 'first']);
    expect(chatClient.attachments, isEmpty);
    expect(draft(), '丙的草稿');
    expect(personaClient.chatPersona.id, 'third');
    expect(readProfileConfigField('persona-loader', 'active-persona'), 'third');
    expect(dataMaintenance.locked, isTrue);
    await tester.tap(find.byTooltip('发送'));
    await tester.pump();
    expect(transport.sent, isEmpty);
    transport.ready.complete();
    await tester.pumpAndSettle();
    expect(dataMaintenance.locked, isFalse);
    expect(personaClient.pendingPackChange, isFalse);
    expect(chatClient.connected, isTrue);
    expect(chatClient.offlineReason, isNull);
    await tester.tap(find.byTooltip('发送'));
    await tester.pump();
    expect(transport.sent, isEmpty);
    expect(chatClient.messages.last.text, '丙的草稿');
    expect(chatClient.busy, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(transport.sent, ['third:丙的草稿']);
    expect(chatClient.busy, isTrue);
    await tester.tap(avatar('second'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(chatClient.busy, isTrue);
    expect(personaClient.chatPersona.id, 'third');
    transport.reply.complete('收到了');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(chatClient.busy, isFalse);

    // 从设置重连也可改选。最终目标连接失败仍要保留草稿和可操作的重试入口。
    await personaClient.switchTo('second');
    shell.settingsPane = ShellPane.persona;
    shell.settingsOpen = true;
    await tester.pumpAndSettle();
    await tester.tap(find.text('重连生效'));
    await tester.pumpAndSettle();
    expect(transport.started.last, 'second');
    await back(tester);
    await tap('first');
    expect(transport.cancelled.last, 'second');
    expect(transport.started.last, 'first');
    transport.ready.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(chatClient.connected, isFalse);
    expect(draft(), '甲的草稿');
    await tester.tap(find.byTooltip('发送'));
    await tester.pump();
    expect(transport.sent, hasLength(1));
    await tester.tap(find.text('重连'));
    await tester.pumpAndSettle();
    await tap('second');
    expect(transport.cancelled.last, 'first');
    transport.ready.complete();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(chatClient.connected, isTrue);
    expect(chatClient.offlineReason, isNull);
    expect(draft(), '乙的草稿');
    expect(chatClient.attachments.single.name, '乙的附件');
    // 数据清空后，即便仍在设置页，后台保留的输入框和各角色的草稿也应失效。
    await tester.tap(destination('设置'));
    await tester.pumpAndSettle();
    chatClient.discardAfterWipe();
    await chatClient.usePersonaHistory(
      MemoryChatHistoryStore(),
      personaId: 'second',
      reload: true,
    );
    await tester.pumpAndSettle();
    await tester.tap(destination('聊天'));
    await tester.pumpAndSettle();
    expect(draft(), isEmpty);
    expect(chatClient.attachments, isEmpty);
    await tap('first');
    transport.ready.complete();
    await tester.pumpAndSettle();
    expect(draft(), isEmpty);
    expect(chatClient.attachments, isEmpty);
    expect(tester.takeException(), isNull);
  }, variant: android);
}

class _SwitchTransport extends DshTransport {
  final started = <String>[];
  final cancelled = <String>[];
  final sent = <String>[];
  final reply = Completer<String>();
  Completer<void> ready = Completer<void>();
  Completer<void>? exiting;

  @override
  Future<void> connect() {
    started.add(personaClient.chatPersona.id);
    ready = Completer<void>();
    return ready.future;
  }

  @override
  void stop() {
    if (started.isEmpty || ready.isCompleted) return;
    cancelled.add(started.last);
    ready.completeError(StateError('已取消的连接不能让新会话离线'));
  }

  @override
  Future<void> close() async => exiting?.future;

  @override
  Stream<String> send(
    String text, {
    List<ChatAttachment> attachments = const [],
  }) {
    sent.add('${personaClient.chatPersona.id}:$text');
    return reply.future.asStream();
  }
}
