import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/design/theme.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_chain.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_history.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_injection.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_injection_model.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_injection_source_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_page.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_types.dart';

import 'support/form_factor.dart';

const _log = '''
2026-12-11 09:20:03 INFO [ondra.prompt-inject] inject.budget=1200 entries=1 chars=210 dropped=0 over=yes
2026-12-11 09:20:03 INFO [ondra.prompt-inject] inject.seg id=anniversary items=1 chars=210 dropped=0 core=no
2026-12-11 09:20:03 INFO [ondra.prompt-inject] inject.src id=mem:f3 block=anniversary lib=memory_fact by=user chars=70
2026-12-11 09:30:05 INFO [ondra.prompt-inject] inject.budget=2048 entries=2 chars=520 dropped=1 over=no
2026-12-11 09:30:05 INFO [ondra.prompt-inject] inject.seg id=pinned items=1 chars=160 dropped=0 core=yes
2026-12-11 09:30:05 INFO [ondra.prompt-inject] inject.seg id=recall items=1 chars=280 dropped=1 core=no
2026-12-11 09:30:05 INFO [ondra.prompt-inject] inject.drop id=mem:f2 block=recall chars=120 reason=over-budget
2026-12-11 09:30:05 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=recall lib=memory_fact by=model chars=88
2026-12-11 09:30:05 INFO [ondra.prompt-inject] inject.src id=promise:p1 block=promises lib=- by=- chars=32
2026-12-11 09:30:05 INFO [ondra.persona-assemble] unrelated log line
''';

const _visibleSnapshot = MemorySnapshot(
  facts: [
    MemoryRecord(
      id: 'f1',
      category: 'event',
      text: '外婆的生日改到周六在宁波过。',
      salience: 90,
      createdAt: null,
      hits: 7,
    ),
    MemoryRecord(
      id: 'f2',
      category: 'event',
      text: '周五原定回宁波给外婆过生日。',
      salience: 75,
      createdAt: null,
    ),
    MemoryRecord(
      id: 'f3',
      category: 'person',
      text: '外婆住在宁波。',
      salience: 60,
      createdAt: null,
    ),
  ],
  links: [],
);

void main() {
  group('召回时间线数据层', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('ondra-injection-');
    });

    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('解析本机日志：多轮按时间倒序，预算/分段/选入/未装入字段齐全', () async {
      final path = '${tmp.path}/ondra-code.log';
      await File(path).writeAsString(_log);
      final timeline = await loadMemoryInjectionLog(logPath: path);
      expect(timeline.note, isNull);
      expect(timeline.turns, hasLength(2));
      expect(timeline.turns.first.at, DateTime(2026, 12, 11, 9, 30, 5));
      expect(timeline.turns.last.at, DateTime(2026, 12, 11, 9, 20, 3));

      final latest = timeline.turns.first;
      expect(latest.budgetChars, 2048);
      expect(latest.usedChars, 520);
      expect(latest.entries, 2);
      expect(latest.dropped, 1);
      expect(latest.overBudget, isFalse);
      expect(latest.segments.map((s) => s.id), ['pinned', 'recall']);
      expect(latest.segments.first.core, isTrue);
      expect(latest.sources, hasLength(2));
      expect(latest.sources.first.id, 'mem:f1');
      expect(latest.sources.first.factId, 'f1');
      expect(latest.sources.first.block, 'recall');
      expect(latest.sources.first.lib, 'memory_fact');
      expect(latest.sources.first.by, 'model');
      expect(latest.sources.first.chars, 88);
      expect(latest.sources.last.factId, isNull, reason: 'promise 不是记忆事实');
      expect(latest.drops.single.factId, 'f2');
      expect(latest.drops.single.reason, 'over-budget');

      final older = timeline.turns.last;
      expect(older.budgetChars, 1200);
      expect(older.overBudget, isTrue);
      expect(older.sources.single.factId, 'f3');
      expect(older.drops, isEmpty);
    });

    test('缺失、空文件、无注入记录与坏行都给出真实原因，不伪造轮次', () async {
      final missing = await loadMemoryInjectionLog(
        logPath: '${tmp.path}/does-not-exist.log',
      );
      expect(missing.turns, isEmpty);
      expect(missing.note, contains('还没有本机插件日志'));

      final emptyPath = '${tmp.path}/empty.log';
      await File(emptyPath).writeAsString('');
      final empty = await loadMemoryInjectionLog(logPath: emptyPath);
      expect(empty.turns, isEmpty);
      expect(empty.note, contains('日志还是空的'));

      final unrelatedPath = '${tmp.path}/unrelated.log';
      await File(unrelatedPath).writeAsString(
        '2026-12-11 09:00:00 INFO [ondra.persona-assemble] hello\n',
      );
      final unrelated = await loadMemoryInjectionLog(logPath: unrelatedPath);
      expect(unrelated.turns, isEmpty);
      expect(unrelated.note, contains('还没有记忆注入记录'));

      final badPath = '${tmp.path}/bad.log';
      await File(badPath).writeAsString(
        '2026-12-11 09:00:00 INFO [ondra.prompt-inject] inject.src id=mem:orphan block=pinned lib=memory_fact by=user chars=20\n'
        '2026-12-11 09:00:01 INFO [ondra.prompt-inject] inject.budget=not-a-number entries=1 chars=10 dropped=0 over=no\n'
        '2026-12-11 09:00:02 INFO [ondra.prompt-inject] inject.budget=800 entries=1 chars=90 dropped=0 over=no\n'
        '2026-12-11 09:00:02 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=recall lib=memory_fact by=user chars=40\n',
      );
      final bad = await loadMemoryInjectionLog(logPath: badPath);
      expect(bad.turns, hasLength(1));
      expect(bad.turns.single.sources.single.factId, 'f1');
      expect(bad.note, contains('无法解析'));
      expect(bad.note, contains('没有对应的预算行'));
    });

    test('按当前星图过滤：只展开可见事实，其他角色/缺失事实只计数', () {
      final raw = parseInjectionLogLines(_log.split('\n'));
      const snapshot = MemorySnapshot(
        facts: [
          MemoryRecord(
            id: 'f1',
            category: 'event',
            text: '外婆的生日改到周六在宁波过。',
            salience: 90,
            createdAt: null,
          ),
          MemoryRecord(
            id: 'f2',
            category: 'event',
            text: '周五原定回宁波给外婆过生日。',
            salience: 75,
            createdAt: null,
          ),
        ],
        links: [],
      );
      final view = projectInjectionTimeline(raw, snapshot);
      expect(view.turns, hasLength(1));
      expect(view.hiddenTurns, 1, reason: '第二轮只对应 f3，当前星图不可见');
      expect(view.turns.single.selected.single.fact.id, 'f1');
      expect(view.turns.single.dropped.single.fact.id, 'f2');
      expect(view.turns.single.hiddenSelected, 1, reason: 'promise 不展开');
      expect(view.turns.single.hiddenDropped, 0);
      expect(view.hiddenItems, 1);
      expect(injectionBlockLabel('recall'), '这会儿想起来的');
      expect(injectionDropReasonLabel('over-budget'), '超出注入预算');
      expect(injectionLibLabel('memory_fact'), '记忆事实');
      expect(injectionByLabel('model'), '角色');
    });
  });

  group('召回时间线界面', () {
    final originalSnapshot = memorySnapshotLoader;
    final originalHistory = memoryHistoryLoader;
    final originalRevisions = memoryRevisions;
    final originalInjection = memoryInjectionLoader;

    tearDown(() {
      memorySnapshotLoader = originalSnapshot;
      memoryHistoryLoader = originalHistory;
      memoryRevisions = originalRevisions;
      memoryInjectionLoader = originalInjection;
    });

    Future<void> pumpPage(WidgetTester tester) async {
      memorySnapshotLoader = () async => _visibleSnapshot;
      memoryHistoryLoader = (_) async => const [];
      memoryRevisions = () => const Stream<StatusRevision>.empty();
      tester.view.physicalSize = const Size(960, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ondraTheme(Brightness.light),
          home: const Material(child: MemoryPage()),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('召回时间线'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Finder inDialog(Finder matching) => find.descendant(
      of: find.byType(MemoryInjectionDialog),
      matching: matching,
    );

    testWidgets('显示每轮选入/未装入与原因，点条目跳记忆链路，旧轮可折叠展开', (tester) async {
      memoryInjectionLoader = () async => parseInjectionLogLines(_log.split('\n'));
      await pumpPage(tester);

      expect(find.byType(MemoryInjectionDialog), findsOneWidget);
      expect(inDialog(find.text('2026-12-11  09:30:05')), findsOneWidget);
      expect(inDialog(find.textContaining('日志选入 2 条')), findsOneWidget);
      expect(inDialog(find.text('外婆的生日改到周六在宁波过。')), findsOneWidget);
      expect(
        inDialog(
          find.text('命中块：这会儿想起来的 · 来源：记忆事实 · 署名：角色 · 88 字'),
        ),
        findsOneWidget,
      );
      expect(inDialog(find.textContaining('来源：记忆事实')), findsOneWidget);
      expect(inDialog(find.textContaining('署名：角色')), findsOneWidget);
      expect(inDialog(find.text('周五原定回宁波给外婆过生日。')), findsOneWidget);
      expect(inDialog(find.textContaining('未装入原因：超出注入预算')), findsOneWidget);
      expect(inDialog(find.textContaining('预算已用 520 / 2048 字')), findsOneWidget);
      expect(inDialog(find.textContaining('另有 1 条不在当前角色可见记忆')), findsOneWidget);

      // 旧的一轮默认折叠，点时间展开。
      expect(inDialog(find.text('外婆住在宁波。')), findsNothing);
      await tester.tap(inDialog(find.text('2026-12-11  09:20:03')));
      await tester.pump();
      expect(inDialog(find.text('外婆住在宁波。')), findsOneWidget);
      expect(inDialog(find.textContaining('超出预算')), findsWidgets);

      // 从选入条目跳回对应事实的链路。
      await tester.tap(inDialog(find.text('外婆的生日改到周六在宁波过。')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MemoryChainDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('无日志/无注入记录时显示真实空态', (tester) async {
      memoryInjectionLoader = () async => const MemoryInjectionTimeline(
        turns: [],
        note: '还没有本机插件日志（ondra-code.log）；聊过一轮后内核会把记忆注入记账写在这里。',
      );
      await pumpPage(tester);
      expect(
        inDialog(find.textContaining('还没有本机插件日志（ondra-code.log）')),
        findsOneWidget,
      );
      expect(inDialog(find.textContaining('日志选入')), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('日志只有其他角色条目时如实说明并隐藏，不泄露事实', (tester) async {
      final raw = parseInjectionLogLines('''
2026-12-11 09:00:00 INFO [ondra.prompt-inject] inject.budget=2048 entries=1 chars=100 dropped=0 over=no
2026-12-11 09:00:00 INFO [ondra.prompt-inject] inject.src id=mem:other block=recall lib=memory_fact by=model chars=30
'''.split('\n'));
      memoryInjectionLoader = () async => raw;
      await pumpPage(tester);
      expect(
        inDialog(find.textContaining('但没有一条能对应当前角色的可见记忆')),
        findsOneWidget,
      );
      expect(inDialog(find.textContaining('日志选入 1 条')), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('读取失败时给出降级说明', (tester) async {
      memoryInjectionLoader = () async => throw StateError('log read failed');
      await pumpPage(tester);
      expect(
        inDialog(find.textContaining('暂时读不到召回时间线')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);
  });
}
