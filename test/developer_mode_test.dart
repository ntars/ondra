import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/app/keychain.dart';
import 'package:ondra/app/notifier.dart';
import 'package:ondra/app/ondra_app.dart';
import 'package:ondra/app/platform_actions.dart';
import 'package:ondra/app/prefs.dart';
import 'package:ondra/design/primitives.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_stub.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-developer/ui/inspection_views.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-logs/ui/log_page.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-logs/ui/log_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-developer/ui/inspection.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/settings_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_body.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/chassis.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/registry.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/shell_state.dart';

class _LocalChat extends DshTransport
    implements SegmentedTransport, ObservableTransport {
  int connections = 0;
  int reads = 0;
  final reading = Completer<Map<String, dynamic>?>();
  @override
  Future<Map<String, dynamic>?> readPluginStatus({bool inspect = false}) {
    expect(inspect, isTrue);
    reads++;
    return reading.future;
  }

  @override
  Stream<ChatChunk> sendObserved(
    String text,
    List<ChatAttachment> attachments,
    InspectedTurn inspection,
  ) => sendChunked(text, attachments: attachments);

  @override
  Stream<ChatChunk> sendChunked(
    String text, {
    List<ChatAttachment> attachments = const [],
  }) async* {
    int segment = 0;
    await for (final part in reply.stream) {
      yield ChatChunk(segment: segment++, text: part);
    }
  }

  final reply = StreamController<String>();
  @override
  Future<void> connect() async => connections++;
  @override
  bool get isConnected => true;
  @override
  Stream<String> send(
    String text, {
    List<ChatAttachment> attachments = const [],
  }) => reply.stream;
  @override
  void stop() => reply.close();
}

void main() {
  late ChatClient original;
  late _LocalChat connection;
  setUp(() async {
    final home = Directory.systemTemp.createTempSync('ondra-dev-test-');
    setPrefHome(home.path);
    writePref('onboardingDone', '1');
    await settingsClient.set('about.developerMode', false);
    final oldProbe = Keychain.existsProbe;
    final oldLog = logEntriesLoader;
    logEntriesLoader = (_, {int maxLines = 200}) async => const [
      LogEntry(time: '00:00', title: '原有对话日志', level: LogLevel.warn),
    ];
    final oldStatus = statusSnapshotLoader;
    final oldWatch = statusRevisions;
    original = chatClient;
    connection = _LocalChat();
    foregroundChat.value = ChatClient(
      transport: connection,
      history: MemoryChatHistoryStore(),
    );
    Keychain.existsProbe = (_) async => false;
    Notifier.probe = NotifierProbe();
    PlatformActions.probe = const PlatformActionsProbe();
    statusSnapshotLoader = ({revision, previous}) async => StatusSnapshot.empty;
    statusRevisions = () => Stream.value((
      database: 0,
      memory: 0,
      emotion: 0,
      files: 0,
      sessions: 0,
      backups: 0,
    ));
    addTearDown(() async {
      await settingsClient.set('about.developerMode', false);
      final active = chatClient;
      foregroundChat.value = original;
      active.dispose();
      Keychain.existsProbe = oldProbe;
      logEntriesLoader = oldLog;
      PlatformActions.probe = null;
      Notifier.probe = null;
      statusSnapshotLoader = oldStatus;
      statusRevisions = oldWatch;
      setPrefHome(null);
      home.deleteSync(recursive: true);
    });
  });

  test('显示模式切换不重连，后台回复归原角色，清空后拒收迟到的明文', () async {
    final first = chatClient;
    await first.connect();
    expect(first.inspection.begin(0, 0), isNull);
    expect(await settingsClient.set('about.developerMode', true), isTrue);
    first.inspection.arm(true);
    final answer = first.send('留一条消息');
    while (!connection.reply.hasListener) {
      await Future<void>.delayed(Duration.zero);
    }
    final turn = first.inspection.turns.single;
    turn.report(<String, dynamic>{
      'turn': 8,
      'stage': 'request',
      'input': '只属于甲',
    });
    final second = ChatClient(history: MemoryChatHistoryStore());
    foregroundChat.value = second;
    connection.reply.add('留给甲的回复');
    await connection.reply.close();
    expect(await answer, SendOutcome.sent);
    expect(second.inspection.turns, isEmpty);
    expect(second.messages, isEmpty);
    expect(first.messages.last.text, '留给甲的回复');
    expect(turn.last('request')?['input'], '只属于甲');
    foregroundChat.value = first;
    second.dispose();
    final pending = first.inspection.begin(4, 0)!;
    await settingsClient.set('about.developerMode', false);
    await settingsClient.set('about.developerMode', true);
    pending.report(<String, dynamic>{
      'turn': 9,
      'stage': 'request',
      'input': '不应保存',
    });
    expect(pending.reports, isEmpty);
    expect(turn.last('request')?['input'], isNull);
    expect(first.inspection.turns, isEmpty);
    expect(connection.connections, 1);
    expect(first.messages.last.text, '留给甲的回复');
    for (int i = 0; i < 80; i++) {
      final sample = first.inspection.begin(2, 0)!;
      sample.mark('处理');
      sample.mark('结束');
      sample.finish('已完成');
    }
    expect(first.inspection.turns, hasLength(DeveloperJournal.capacity));
    expect(
      first.inspection.events.every(
        (e) => e.turn! >= first.inspection.turns.last.number,
      ),
      isTrue,
    );
    first.discardAfterWipe();
    expect(first.inspection.events, isEmpty);
  });

  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.windows,
    TargetPlatform.macOS,
  ]) {
    testWidgets('从关于开启，原聊天展开当轮，原日志检索并退出，始终保留导航与草稿', (tester) async {
      final phone = platform == TargetPlatform.android;
      tester.view.physicalSize = phone
          ? const Size(320, 640)
          : const Size(1040, 740);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = phone ? 1.3 : 1;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(const OndraApp());
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump();
      final shell = ShellScope.of(tester.element(find.byType(OndraChassis)));
      final before = OndraRegistry.available.map((e) => e.id).toList();
      expect(before, isNot(contains('developer')));
      final client = chatClient;
      await tester.enterText(find.byType(TextField).first, '仍在编辑这句话');
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f.first);
        await tester.pumpAndSettle();
        await tester.tap(f.first);
        await tester.pumpAndSettle();
      }

      Finder tab(String value) => find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(value),
      );
      if (phone) {
        await tap(tab('设置'));
        await tap(find.text('帮助与反馈'));
        await tap(find.text('关于空谷'));
        await tap(find.text('开发者模式'));
      } else {
        shell.settingsPane = ShellPane.about;
        shell.settingsOpen = true;
        await tester.pumpAndSettle();
        expect(find.text('开发者模式'), findsOneWidget);
        await tap(find.byType(OndraSwitch));
      }

      expect(settingsClient.developerMode, isTrue);
      expect(OndraRegistry.available.map((e) => e.id), before);
      expect(find.text('打开开发者面板'), findsNothing);
      if (phone) {
        await tap(tab('设置'));
        await tap(find.text('对话偏好'));
      } else {
        shell.settingsOpen = false;
        await tester.pumpAndSettle();
        shell.settingsPane = ShellPane.persona;
        shell.settingsOpen = true;
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('dialog.timeMode'), findsOneWidget);
      await tap(find.text('仅下一轮记录文本'));
      expect(client.inspection.armed, isTrue);
      if (phone) {
        await tap(tab('聊天'));
      } else {
        shell.settingsOpen = false;
        await tester.pumpAndSettle();
      }
      expect(find.text('仍在编辑这句话'), findsOneWidget);
      await tap(find.text('取消记录'));
      expect(client.inspection.armed, isFalse);
      await client.connect();
      final answer = client.send('多段测试');
      await tester.pump();
      final turn = client.inspection.turns.single;
      turn.report(<String, dynamic>{
        'turn': 2,
        'stage': 'request',
        'model': 'test',
        'provider': 'fixture',
        'messages': 1,
        'system': '默认不保存这段文本',
        'memory': {'recallItems': 1, 'recallSuppressed': 2, 'recallDropped': 1},
      });
      turn.report(<String, dynamic>{
        'turn': 2,
        'stage': 'route',
        'model': 'actual-model',
        'provider': 'fixture',
      });
      connection.reply
        ..add('第一段')
        ..add('第二段');
      unawaited(connection.reply.close());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(await answer, SendOutcome.sent);
      expect(client.messages.map(client.inspectionFor).nonNulls, [turn]);
      expect(client.inspectionFor(client.messages.last), same(turn));
      expect(find.text('本轮详情'), findsOneWidget);
      await tap(find.text('本轮详情'));
      expect(find.text('actual-model'), findsOneWidget);
      expect(find.text('记忆与上下文筛选'), findsOneWidget);
      expect(find.text('默认不保存这段文本'), findsNothing);
      expect(find.text('本轮详情').hitTestable(), findsOneWidget);
      expect(find.text('本轮收到 6 字，共 2 段。').hitTestable(), findsOneWidget);
      await tap(find.text('本轮详情'));
      expect(find.text('actual-model'), findsNothing);
      if (phone) {
        await tap(tab('状态'));
        expect(find.byTooltip('开发者'), findsNothing);
        await tap(find.text('运行细节'));
        expect(find.text('人设版本'), findsOneWidget);
        expect(connection.reads, 1);
        await tap(tab('设置'));
        await tap(tab('设置'));
        await tap(find.text('记忆'));
        await tap(find.text('记忆召回'));
        expect(find.textContaining('选入回忆 1 条'), findsOneWidget);
        await tap(tab('设置'));
        await tap(find.text('模型连接'));
        expect(find.text('最近模型请求'), findsOneWidget);
        expect(find.text('actual-model'), findsOneWidget);
        await tap(tab('设置'));
        await tap(find.text('帮助与反馈'));
        await tap(find.text('对话日志'));
      } else {
        shell.activeId = 'log-dialog';
        await tester.pumpAndSettle();
      }
      expect(find.text('原有对话日志'), findsOneWidget);
      await tap(find.text('警告'));
      await tap(find.text('高级日志'));
      final query = find.descendant(
        of: find.byType(AdvancedEvents),
        matching: find.byType(TextField),
      );
      await tester.enterText(query, 'ACTUAL-MODEL');
      await tester.pumpAndSettle();
      expect(find.text('开始发送'), findsNothing);
      await tap(find.text('网关转发'));
      expect(find.text('actual-model'), findsOneWidget);
      expect(find.text('首段可见'), findsOneWidget);
      client.inspection.note('收到主动消息', '11 字');
      await tester.enterText(query, '#1');
      await tester.pumpAndSettle();
      expect(find.text('收到主动消息'), findsNothing);
      expect(find.text('开始发送'), findsOneWidget);
      expect(find.text('网关转发'), findsOneWidget);
      if (phone) {
        for (final name in ['聊天', '状态', '插件', '设置']) {
          expect(tab(name).hitTestable(), findsOneWidget);
        }
      }
      await settingsClient.set('about.developerMode', false);
      await tester.pumpAndSettle();
      expect(find.text('高级日志'), findsNothing);
      expect(find.text('原有对话日志'), findsOneWidget);
      expect(OndraRegistry.available.map((e) => e.id), before);
      if (phone) {
        await tap(tab('聊天'));
      } else {
        shell.activeId = OndraRegistry.chatId;
        await tester.pumpAndSettle();
      }
      expect(chatClient, same(client));
      expect(client.inspection.turns, isEmpty);
      expect(find.text('本轮详情'), findsNothing);
      expect(find.text('仍在编辑这句话'), findsOneWidget);
      expect(client.messages.last.text, '第二段');
      expect(connection.connections, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('被过滤的回复可直接展开原因，长提示词局部滚动，换角色关闭详情', (tester) async {
    final first = chatClient;
    await settingsClient.set('about.developerMode', true);
    final journal = first.inspection;
    journal.arm(true);
    final turn = journal.begin(2, 0)!;
    final prompt = '测试文字' * 2700;
    turn.report(<String, dynamic>{
      'turn': 3,
      'stage': 'request',
      'system': prompt,
      'systemChars': prompt.length,
    });
    turn.report(<String, dynamic>{
      'turn': 3,
      'stage': 'filter',
      'regenerate': true,
      'before': 14,
      'after': 0,
      'steps': [
        {'step': 'emotion-consistency', 'before': 14, 'after': 0},
      ],
    });
    turn.finish('回复失败', reason: '请求失败');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: AdvancedEvents())),
      ),
    );
    await tester.tap(find.text('回复失败'));
    await tester.pumpAndSettle();
    expect(find.text('「情绪表达」检查移除了剩余正文，角色没有发出回复。'), findsOneWidget);
    final textHeader = find.textContaining('仅本机查看');
    await tester.ensureVisible(textHeader);
    await tester.pumpAndSettle();
    await tester.tap(textHeader);
    await tester.pumpAndSettle();
    final content = find.byType(SelectableText);
    expect(tester.widget<SelectableText>(content).data, prompt);
    expect(
      tester.getSize(content).height,
      lessThan(tester.getSize(find.byType(Scaffold)).height),
    );
    final second = ChatClient(history: MemoryChatHistoryStore());
    foregroundChat.value = second;
    await tester.pumpAndSettle();
    expect(content, findsNothing);
    expect(find.text('回复失败'), findsNothing);
    foregroundChat.value = first;
    await tester.pumpAndSettle();
    expect(content, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    second.dispose();
  });

  testWidgets('状态展开才读数，切换聊天后不会显示上个角色迟到的读数', (tester) async {
    final first = chatClient;
    await first.connect();
    await settingsClient.set('about.developerMode', true);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatusInspection(snapshot: null, gap: 10),
          ),
        ),
      ),
    );
    expect(connection.reads, 0);
    await tester.tap(find.text('运行细节'));
    await tester.pump();
    expect(connection.reads, 1);
    final second = ChatClient(history: MemoryChatHistoryStore());
    foregroundChat.value = second;
    await tester.pump();
    connection.reading.complete({
      'inspection': {'node': '旧进程'},
    });
    await tester.pumpAndSettle();
    expect(find.text('旧进程'), findsNothing);
    expect(find.text('人设版本'), findsNothing);
    await tester.tap(find.text('运行细节'));
    await tester.pump();
    expect(find.text('内核未连接'), findsOneWidget);
    expect(connection.connections, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    foregroundChat.value = first;
    second.dispose();
  });
}
