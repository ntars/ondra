import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/app/sqlite_cli.dart';
import 'package:ondra/design/dialog.dart';
import 'package:ondra/design/theme.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_chain.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_event_model.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_source_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/profile_config_io.dart'
    show debugProfileConfigFileOverride;

import 'support/form_factor.dart';
import 'support/memory_views.dart';

const _eventTable = '''
create table memory_event_member (
  fact_id text not null,
  event_id text not null,
  version_id text not null,
  owner_key text not null,
  session_id text not null,
  stage text not null,
  at integer not null,
  ordinal integer not null,
  is_primary integer not null default 1,
  annotations text,
  primary key (fact_id, event_id)
) strict;
''';

Future<void> _sql(String path, String sql) async {
  final cli = ondraSqliteCli;
  if (cli == null) throw StateError('sqlite3 missing');
  final p = await Process.start(cli, [path]);
  p.stdin.write(sql);
  await p.stdin.close();
  final err = await p.stderr.transform(utf8.decoder).join();
  final code = await p.exitCode;
  if (code != 0) throw StateError(err);
}

Future<void> _seedEvents(
  String path, {
  bool annotations = true,
  bool includeTable = true,
}) async {
  final table = annotations
      ? _eventTable
      : _eventTable.replaceFirst(',\n  annotations text', '');
  final cols =
      'fact_id, event_id, version_id, owner_key, session_id, stage, at, ordinal, is_primary'
      '${annotations ? ', annotations' : ''}';
  String row(String fact, String version, String owner, String session,
      String stage, int at, String? annotation) {
    final tail = annotations ? ", ${annotation == null ? 'null' : "'${annotation.replaceAll("'", "''")}'"}" : '';
    return "('$fact','event-a','$version','$owner','$session','$stage',$at,0,1$tail)";
  }
  final rows = [
    row('f1', 'v1', 'alice', 's1', 'open', 100,
        '{"kind":"report","focus":[0,2,0],"peer":[2,4,0],"change":true,"during":[{"stage":"step"}]}'),
    row('f2', 'v2', 'alice', 's1', 'step', 200, '{"kind":"guess"}'),
    row('f3', 'v3', 'alice', 's1', 'result', 300, 'not-json'),
    row('f4', 'v4', 'alice', 's1', 'step', 250, null),
    row('f6', 'v6', 'bob', 's1', 'open', 400, '{"kind":"report"}'),
    row('f7', 'v7', 'alice', 's2', 'open', 500, null),
  ].join(',\n  ');
  final views = includeTable
      ? memoryViewDdl
      : '''
create view v_event_members as
select fact_id, version_id, event_id, owner_key, session_id, stage, at, ordinal, is_primary
  from memory_event_member;
create view v_event_member_annotations as
select fact_id, annotations from memory_event_member where annotations is not null;
''';
  await _sql(path, '''
${includeTable ? table : ''}
$views
${includeTable ? 'insert into memory_event_member ($cols) values\n  $rows;' : ''}
''');
}

Future<void> _seedMultiEvents(String path) async {
  await _sql(path, '''
$_eventTable
$memoryViewDdl
insert into memory_event_member
  (fact_id,event_id,version_id,owner_key,session_id,stage,at,ordinal,is_primary,annotations)
values
  ('f1','event-a','v1','alice','s1','open',100,0,1,'{"kind":"report","focus":[0,2,0],"during":[{"stage":"step"}]}'),
  ('f1','event-b','v1','alice','s1','milestone',150,1,0,null),
  ('f2','event-a','v2','alice','s1','step',200,0,1,null),
  ('f3','event-b','v3','alice','s1','result',300,0,1,'{"kind":"guess"}'),
  ('f4','event-a','v4','alice','s1','step',250,0,1,null),
  ('f5','event-b','v5','alice','s1','step',350,0,1,null);
''');
}

MemoryEventSnapshot _eventSnapshot({bool annotations = true}) =>
    MemoryEventSnapshot(
      byFact: {
        'f1': MemoryEventMember(
          factId: 'f1',
          eventId: 'event-a',
          stage: 'open',
          at: DateTime(2026, 12, 8, 9, 0),
          ordinal: 0,
          annotation: annotations
              ? const MemoryEventAnnotation(
                  kind: 'report',
                  hasFocus: true,
                  hasPeer: true,
                  change: false,
                  during: 1,
                )
              : null,
        ),
        'f2': MemoryEventMember(
          factId: 'f2',
          eventId: 'event-a',
          stage: 'step',
          at: DateTime(2026, 12, 8, 10, 0),
          ordinal: 0,
        ),
        'f3': MemoryEventMember(
          factId: 'f3',
          eventId: 'event-a',
          stage: 'result',
          at: DateTime(2026, 12, 8, 11, 0),
          ordinal: 0,
        ),
      },
      byEvent: const {
        'event-a': [
          MemoryEventMember(
            factId: 'f1',
            eventId: 'event-a',
            stage: 'open',
            at: null,
            ordinal: 0,
            annotation: MemoryEventAnnotation(
              kind: 'report',
              hasFocus: true,
              hasPeer: true,
              change: false,
              during: 1,
            ),
          ),
          MemoryEventMember(
            factId: 'f2',
            eventId: 'event-a',
            stage: 'step',
            at: null,
            ordinal: 0,
          ),
          MemoryEventMember(
            factId: 'f3',
            eventId: 'event-a',
            stage: 'result',
            at: null,
            ordinal: 0,
          ),
        ],
      },
      hiddenByEvent: const {'event-a': 1},
      annotationsEnabled: annotations,
      annotationsReadable: annotations,
      annotationsNote: annotations
          ? null
          : '事件标注实验开关 event-annotations 关闭：只显示主事件成员与阶段，不读取可选标注。',
    );

const _eventFacts = MemorySnapshot(
  facts: [
    MemoryRecord(
      id: 'f1',
      category: 'event',
      text: '报名了摄影比赛。',
      salience: 80,
      createdAt: null,
    ),
    MemoryRecord(
      id: 'f2',
      category: 'event',
      text: '摄影比赛时吵架了。',
      salience: 75,
      createdAt: null,
    ),
    MemoryRecord(
      id: 'f3',
      category: 'event',
      text: '摄影比赛拿了银奖。',
      salience: 90,
      createdAt: null,
    ),
  ],
  links: [],
);

void main() {
  group('事件阶段数据层', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('ondra-events-');
    });

    tearDown(() async {
      debugProfileConfigFileOverride = null;
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('读取可见事件成员与阶段顺序，按角色/会话/可见快照过滤', () async {
      final path = '${tmp.path}/ondra.db';
      await _seedEvents(path);
      final snapshot = await loadMemoryEventSnapshot(
        visibleIds: ['f1', 'f2', 'f3'],
        personaId: 'alice',
        dbPath: path,
        eventAnnotationsEnabled: false,
      );
      expect(snapshot.note, isNull);
      expect(snapshot.annotationsEnabled, isFalse);
      expect(snapshot.annotationsNote, contains('event-annotations 关闭'));
      expect(snapshot.byFact.keys, unorderedEquals(['f1', 'f2', 'f3']));
      final chain = snapshot.byEvent['event-a']!;
      expect(chain.map((m) => m.factId), ['f1', 'f2', 'f3']);
      expect(chain.map((m) => m.stage), ['open', 'step', 'result']);
      expect(snapshot.hiddenByEvent['event-a'], 1, reason: 'f4 不在可见快照；f6/f7 属于其他角色/会话');
      expect(snapshot.byFact['f2']!.stage, 'step');
      expect(memoryEventStageLabel('open'), '开端');
      expect(memoryEventStageLabel('milestone'), '转折');
      expect(memoryEventStageLabel('reopen'), '重新开始');
      expect(memoryEventStageLabel('past'), '此前结果（以后续为准）');
      expect(memoryEventStageLabel('unknown'), 'unknown');

      final narrow = await loadMemoryEventSnapshot(
        visibleIds: ['f1', 'f3'],
        personaId: 'alice',
        dbPath: path,
        eventAnnotationsEnabled: false,
      );
      expect(narrow.byEvent['event-a']!.map((m) => m.factId), ['f1', 'f3']);
      expect(narrow.hiddenByEvent['event-a'], 2);
    });

    test('开关关闭不读标注；开启读摘要并忽略坏标注；配置字段可自动识别', () async {
      final path = '${tmp.path}/ondra.db';
      await _seedEvents(path);
      final enabled = await loadMemoryEventSnapshot(
        visibleIds: ['f1', 'f2', 'f3'],
        personaId: 'alice',
        dbPath: path,
        eventAnnotationsEnabled: true,
      );
      expect(enabled.annotationsEnabled, isTrue);
      expect(enabled.annotationsReadable, isTrue);
      final annotation = enabled.byFact['f1']!.annotation!;
      expect(memoryEventAnnotationSummary(annotation), '报告 · 聚焦 · 涉及人物 · 有变化 · 期间发生 1 件');
      expect(memoryEventAnnotationSummary(enabled.byFact['f2']!.annotation!), '猜测');
      expect(enabled.byFact['f3']!.annotation, isNull);
      expect(enabled.annotationsNote, contains('1 条事件标注无法解析'));

      final patch = File('${tmp.path}/cordis.patch.yml')
        ..writeAsStringSync('''
- insert:
    - id: ondra-memory-graph
      name: '@ondra/cordis-plugin-ondra-memory-graph'
      config:
        event-annotations: true
''');
      debugProfileConfigFileOverride = patch.path;
      final configured = await loadMemoryEventSnapshot(
        visibleIds: ['f1'],
        personaId: 'alice',
        dbPath: path,
      );
      expect(configured.annotationsEnabled, isTrue);
      expect(configured.byFact['f1']!.annotation, isNotNull);

      patch.writeAsStringSync('''
- insert:
    - id: ondra-memory-graph
      name: '@ondra/cordis-plugin-ondra-memory-graph'
      config:
        event-annotations: false
''');
      final off = await loadMemoryEventSnapshot(
        visibleIds: ['f1'],
        personaId: 'alice',
        dbPath: path,
      );
      expect(off.annotationsEnabled, isFalse);
      expect(off.annotationsReadable, isFalse);
      expect(off.byFact['f1']!.annotation, isNull);
    });

    test('旧库缺库/缺视图/缺表/缺列与缺标注列时如实降级', () async {
      final missing = await loadMemoryEventSnapshot(
        visibleIds: ['f1'],
        personaId: 'alice',
        dbPath: '${tmp.path}/missing.db',
      );
      expect(missing.isEmpty, isTrue);
      expect(missing.note, contains('还没有可供本机读取的记忆库'));

      final emptyDb = '${tmp.path}/empty.db';
      await File(emptyDb).writeAsString('');
      final noView = await loadMemoryEventSnapshot(
        visibleIds: ['f1'],
        personaId: 'alice',
        dbPath: emptyDb,
        eventAnnotationsEnabled: false,
      );
      expect(noView.isEmpty, isTrue);
      expect(noView.note, contains('没有事件成员视图'));

      final noTable = '${tmp.path}/notable.db';
      await _seedEvents(noTable, includeTable: false);
      final noTableSnapshot = await loadMemoryEventSnapshot(
        visibleIds: ['f1'],
        personaId: 'alice',
        dbPath: noTable,
      );
      expect(noTableSnapshot.isEmpty, isTrue);
      expect(noTableSnapshot.note, contains('还没有事件成员表'));

      final oldTable = '${tmp.path}/old.db';
      await _sql(oldTable, '''
create table memory_event_member (
  fact_id text primary key not null, event_id text not null, stage text not null
) strict;
create view v_event_members as
select fact_id, version_id, event_id, owner_key, session_id, stage, at, ordinal
  from memory_event_member;
create view v_event_member_annotations as
select fact_id, annotations from memory_event_member;
insert into memory_event_member values ('f1','event-a','open');
''');
      final old = await loadMemoryEventSnapshot(
        visibleIds: ['f1'],
        personaId: 'alice',
        dbPath: oldTable,
      );
      expect(old.isEmpty, isTrue);
      expect(old.note, contains('旧结构'));

      final oldTableNewView = '${tmp.path}/old-newview.db';
      await _sql(oldTableNewView, '''
create table memory_event_member (
  fact_id text primary key not null, version_id text not null, event_id text not null,
  owner_key text not null, session_id text not null, stage text not null,
  at integer not null, ordinal integer not null
) strict;
create view v_event_members as
select fact_id, version_id, event_id, owner_key, session_id, stage, at, ordinal, is_primary
  from memory_event_member;
create view v_event_member_annotations as
select fact_id, annotations from memory_event_member where annotations is not null;
insert into memory_event_member values ('f1','v1','event-a','alice','s1','open',100,0);
''');
      final oldNewView = await loadMemoryEventSnapshot(
        visibleIds: ['f1'],
        personaId: 'alice',
        dbPath: oldTableNewView,
        eventAnnotationsEnabled: false,
      );
      expect(oldNewView.isEmpty, isTrue);
      expect(oldNewView.note, contains('旧结构'));

      final noAnnotations = '${tmp.path}/no-annotations.db';
      await _seedEvents(noAnnotations, annotations: false);
      final degraded = await loadMemoryEventSnapshot(
        visibleIds: ['f1', 'f2'],
        personaId: 'alice',
        dbPath: noAnnotations,
        eventAnnotationsEnabled: true,
      );
      expect(degraded.byFact.keys, unorderedEquals(['f1', 'f2']));
      expect(degraded.annotationsReadable, isFalse);
      expect(degraded.annotationsNote, contains('缺少可选事件标注列或视图'));
    });
    test('一条事实属于多个事件：主事件与附加事件阶段独立，隐藏成员只计数', () async {
      final path = '${tmp.path}/ondra.db';
      await _seedMultiEvents(path);
      final snapshot = await loadMemoryEventSnapshot(
        visibleIds: ['f1', 'f2', 'f3'],
        personaId: 'alice',
        dbPath: path,
        eventAnnotationsEnabled: true,
      );
      expect(snapshot.note, isNull);
      expect(snapshot.byFact.keys, unorderedEquals(['f1', 'f2', 'f3']));
      final primary = snapshot.byFact['f1']!;
      expect(primary.eventId, 'event-a');
      expect(primary.stage, 'open');
      expect(primary.isPrimary, isTrue);
      final all = snapshot.membersOf('f1');
      expect(all.map((m) => m.eventId), ['event-a', 'event-b']);
      expect(all.map((m) => m.stage), ['open', 'milestone']);
      expect(all.map((m) => m.isPrimary), [true, false]);
      expect(all[1].ordinal, 1);
      expect(snapshot.byEvent['event-a']!.map((m) => m.factId), ['f1', 'f2']);
      expect(snapshot.byEvent['event-b']!.map((m) => m.factId), ['f1', 'f3']);
      expect(snapshot.byEvent['event-a']!.first.annotation, isNotNull);
      expect(snapshot.byEvent['event-b']!.first.annotation, isNull);
      expect(snapshot.byEvent['event-b']!.first.isPrimary, isFalse);
      expect(snapshot.hiddenByEvent['event-a'], 1);
      expect(snapshot.hiddenByEvent['event-b'], 1);

      final narrow = await loadMemoryEventSnapshot(
        visibleIds: ['f1', 'f3'],
        personaId: 'alice',
        dbPath: path,
        eventAnnotationsEnabled: true,
      );
      expect(narrow.byEvent['event-a']!.map((m) => m.factId), ['f1']);
      expect(narrow.hiddenByEvent['event-a'], 2);
      expect(narrow.hiddenByEvent['event-b'], 1);
      expect(narrow.byFact['f3']!.eventId, 'event-b');
      expect(narrow.byFact['f3']!.annotation, isNotNull);
      expect(narrow.byFact['f1']!.eventId, 'event-a');
    });

    test('旧视图缺少 is_primary 时按顺序推导主事件并说明降级', () async {
      final path = '${tmp.path}/legacy-view.db';
      await _sql(path, '''
$_eventTable
create view v_event_members as
select fact_id, version_id, event_id, owner_key, session_id, stage, at, ordinal
  from memory_event_member;
create view v_event_member_annotations as
select fact_id, annotations from memory_event_member where annotations is not null;
insert into memory_event_member
  (fact_id,event_id,version_id,owner_key,session_id,stage,at,ordinal,is_primary,annotations)
values
  ('f1','event-b','v1','alice','s1','milestone',50,0,0,null),
  ('f1','event-a','v1','alice','s1','open',100,0,1,'{"kind":"report"}');
''');
      final snapshot = await loadMemoryEventSnapshot(
        visibleIds: ['f1'],
        personaId: 'alice',
        dbPath: path,
        eventAnnotationsEnabled: true,
      );
      expect(snapshot.note, contains('旧版事件视图缺少主事件标记'));
      expect(snapshot.byFact['f1']!.eventId, 'event-b');
      expect(snapshot.byFact['f1']!.isPrimary, isTrue);
      expect(snapshot.membersOf('f1').map((m) => m.eventId), ['event-b', 'event-a']);
      expect(snapshot.byEvent['event-b']!.first.annotation, isNotNull);
      expect(snapshot.byEvent['event-a']!.first.annotation, isNull);
    });
  });

  group('事件阶段界面', () {
    Future<void> pumpChain(
      WidgetTester tester, {
      MemoryEventSnapshot? events,
      MemoryEventLoader? loader,
      MemorySnapshot snapshot = _eventFacts,
    }) async {
      tester.view.physicalSize = const Size(960, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ondraTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => OndraDialog.show<void>(
                    context,
                    MemoryChainDialog(
                      snapshot: snapshot,
                      initialId: 'f1',
                      persona: 'alice',
                      historyLoader: (_) async => const [],
                      eventsLoader:
                          loader ??
                          ({
                            required List<String> visibleIds,
                            String? personaId,
                            String? dbPath,
                            bool? eventAnnotationsEnabled,
                          }) async =>
                              events ?? _eventSnapshot(),
                    ),
                  ),
                  child: const Text('打开链路'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开链路'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Finder inDialog(Finder matching) => find.descendant(
      of: find.byType(MemoryChainDialog),
      matching: matching,
    );

    testWidgets('显示事件、当前阶段、成员顺序与标注，点同事件成员切换并返回', (tester) async {
      await pumpChain(tester);
      expect(find.byType(MemoryChainDialog), findsOneWidget);
      expect(inDialog(find.text('事件 event-a')), findsOneWidget);
      expect(inDialog(find.textContaining('当前阶段：开端 · 第 1 位（当前可见）')), findsOneWidget);
      expect(inDialog(find.text('1 · 开端')), findsOneWidget);
      expect(inDialog(find.text('2 · 进展')), findsOneWidget);
      expect(inDialog(find.text('3 · 结果')), findsOneWidget);
      expect(inDialog(find.text('报名了摄影比赛。')), findsWidgets);
      expect(inDialog(find.text('摄影比赛时吵架了。')), findsOneWidget);
      expect(inDialog(find.text('摄影比赛拿了银奖。')), findsOneWidget);
      expect(inDialog(find.textContaining('事件标注：报告 · 聚焦 · 涉及人物 · 期间发生 1 件')), findsOneWidget);
      expect(inDialog(find.textContaining('同事件另有 1 条成员不在当前可见记忆')), findsOneWidget);
      expect(inDialog(find.textContaining('只展示当前角色可见快照内的事实')), findsOneWidget);

      await tester.ensureVisible(inDialog(find.text('摄影比赛时吵架了。')));
      await tester.pump();
      await tester.tap(inDialog(find.text('摄影比赛时吵架了。')));
      await tester.pump();
      await tester.pump();
      expect(inDialog(find.textContaining('当前阶段：进展 · 第 2 位（当前可见）')), findsOneWidget);
      expect(inDialog(find.text('返回上一条')), findsOneWidget);

      await tester.tap(find.text('返回上一条'));
      await tester.pump();
      await tester.pump();
      expect(inDialog(find.textContaining('当前阶段：开端 · 第 1 位（当前可见）')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('无事件成员与开关关闭时显示真实空态和说明', (tester) async {
      await pumpChain(
        tester,
        events: const MemoryEventSnapshot.empty(
          annotationsEnabled: false,
          annotationsNote: '事件标注实验开关 event-annotations 关闭：只显示主事件成员与阶段，不读取可选标注。',
        ),
      );
      expect(inDialog(find.text('这条记忆没有登记事件成员/阶段。')), findsOneWidget);
      expect(inDialog(find.textContaining('event-annotations 关闭')), findsOneWidget);
      expect(inDialog(find.textContaining('当前阶段')), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('旧库缺视图与读取失败时降级，不伪造事件链', (tester) async {
      await pumpChain(
        tester,
        events: const MemoryEventSnapshot.empty(
          note: '旧版记忆库没有事件成员视图（v_event_members）；需要内核更新后重启创建，未显示阶段链。',
        ),
      );
      expect(
        inDialog(find.textContaining('旧版记忆库没有事件成员视图')),
        findsOneWidget,
      );
      expect(inDialog(find.textContaining('当前阶段')), findsNothing);
      expect(inDialog(find.textContaining('没有登记事件成员')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('关闭'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await pumpChain(
        tester,
        loader: ({
          required List<String> visibleIds,
          String? personaId,
          String? dbPath,
          bool? eventAnnotationsEnabled,
        }) async => throw StateError('events unavailable'),
      );
      expect(
        inDialog(find.textContaining('暂时读不到事件阶段')),
        findsOneWidget,
      );
      expect(inDialog(find.textContaining('当前阶段')), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('一条事实属于多个事件时分节展示，当前成员高亮，点击切换链路并返回', (tester) async {
      const multi = MemoryEventSnapshot(
        byFact: {
          'f1': MemoryEventMember(
            factId: 'f1',
            eventId: 'event-a',
            stage: 'open',
            at: null,
            ordinal: 0,
            isPrimary: true,
            annotation: MemoryEventAnnotation(
              kind: 'report',
              hasFocus: true,
              hasPeer: true,
              change: false,
              during: 1,
            ),
          ),
          'f2': MemoryEventMember(
            factId: 'f2',
            eventId: 'event-a',
            stage: 'step',
            at: null,
            ordinal: 0,
          ),
          'f3': MemoryEventMember(
            factId: 'f3',
            eventId: 'event-b',
            stage: 'result',
            at: null,
            ordinal: 0,
          ),
        },
        byFactMembers: {
          'f1': [
            MemoryEventMember(
              factId: 'f1',
              eventId: 'event-a',
              stage: 'open',
              at: null,
              ordinal: 0,
              isPrimary: true,
            ),
            MemoryEventMember(
              factId: 'f1',
              eventId: 'event-b',
              stage: 'milestone',
              at: null,
              ordinal: 1,
              isPrimary: false,
            ),
          ],
          'f2': [
            MemoryEventMember(
              factId: 'f2',
              eventId: 'event-a',
              stage: 'step',
              at: null,
              ordinal: 0,
            ),
          ],
          'f3': [
            MemoryEventMember(
              factId: 'f3',
              eventId: 'event-b',
              stage: 'result',
              at: null,
              ordinal: 0,
            ),
          ],
        },
        byEvent: {
          'event-a': [
            MemoryEventMember(
              factId: 'f1',
              eventId: 'event-a',
              stage: 'open',
              at: null,
              ordinal: 0,
              isPrimary: true,
              annotation: MemoryEventAnnotation(
                kind: 'report',
                hasFocus: true,
                hasPeer: true,
                change: false,
                during: 1,
              ),
            ),
            MemoryEventMember(
              factId: 'f2',
              eventId: 'event-a',
              stage: 'step',
              at: null,
              ordinal: 0,
            ),
          ],
          'event-b': [
            MemoryEventMember(
              factId: 'f1',
              eventId: 'event-b',
              stage: 'milestone',
              at: null,
              ordinal: 1,
              isPrimary: false,
            ),
            MemoryEventMember(
              factId: 'f3',
              eventId: 'event-b',
              stage: 'result',
              at: null,
              ordinal: 0,
            ),
          ],
        },
        hiddenByEvent: {'event-a': 1, 'event-b': 2},
        annotationsEnabled: true,
        annotationsReadable: true,
      );
      await pumpChain(tester, events: multi);
      expect(inDialog(find.textContaining('这条记忆同时属于 2 个事件')), findsOneWidget);
      expect(inDialog(find.text('主事件 · 事件 event-a')), findsOneWidget);
      expect(inDialog(find.text('其他事件 · 事件 event-b')), findsOneWidget);
      expect(inDialog(find.textContaining('当前阶段：开端 · 第 1 位（当前可见）')), findsOneWidget);
      expect(inDialog(find.textContaining('当前阶段：转折 · 第 1 位（当前可见）')), findsOneWidget);
      expect(inDialog(find.text('1 · 开端')), findsOneWidget);
      expect(inDialog(find.text('2 · 进展')), findsOneWidget);
      expect(inDialog(find.text('1 · 转折')), findsOneWidget);
      expect(inDialog(find.text('2 · 结果')), findsOneWidget);
      expect(inDialog(find.textContaining('事件标注：报告 · 聚焦 · 涉及人物 · 期间发生 1 件')), findsOneWidget);
      expect(inDialog(find.textContaining('同事件另有 1 条成员不在当前可见记忆')), findsOneWidget);
      expect(inDialog(find.textContaining('同事件另有 2 条成员不在当前可见记忆')), findsOneWidget);
      expect(inDialog(find.textContaining('只展示当前角色可见快照内的事实')), findsOneWidget);

      await tester.ensureVisible(inDialog(find.text('摄影比赛拿了银奖。')));
      await tester.pump();
      await tester.tap(inDialog(find.text('摄影比赛拿了银奖。')));
      await tester.pump();
      await tester.pump();
      expect(inDialog(find.text('事件 event-b')), findsOneWidget);
      expect(inDialog(find.textContaining('当前阶段：结果 · 第 2 位（当前可见）')), findsOneWidget);
      expect(inDialog(find.text('返回上一条')), findsOneWidget);

      await tester.tap(find.text('返回上一条'));
      await tester.pump();
      await tester.pump();
      expect(inDialog(find.textContaining('这条记忆同时属于 2 个事件')), findsOneWidget);
      expect(inDialog(find.textContaining('当前阶段：开端 · 第 1 位（当前可见）')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);
  });
}
