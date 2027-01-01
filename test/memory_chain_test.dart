import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/app/sqlite_cli.dart';
import 'package:ondra/design/theme.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/contracts/memory_current.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_stub.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_chain.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_event_model.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_history.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_model.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_page.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_source_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/persona_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_types.dart';

import 'support/form_factor.dart';
import 'support/memory_views.dart';

const String _schema = '''
create table memory_fact (
  id text primary key not null, kind text not null, category text not null,
  channel text not null, text text not null, summary text, subject text,
  salience real not null default 50, arousal real not null default 0.5,
  stability_hours real not null default 24, stability_mult real not null default 1,
  times_said integer not null default 0, hits integer not null default 0,
  revisions integer not null default 0, created_at integer not null,
  last_seen_at integer not null, last_hit_at integer, archived integer not null default 0,
  sealed integer not null default 0, source_raw_id text, old_text text, evidence text,
  status text not null default 'active', by text not null default 'model',
  happened_at integer, owner_key text, scope text not null default 'private',
  scope_group text not null default '', trust_score real not null default 1,
  conflict_flag integer not null default 0, prior_texts text, source_claims text
) strict;
create table memory_raw (
  id text primary key not null, turn_id text not null, role text not null,
  text text not null, created_at integer not null, meta text,
  redacted integer not null default 0
) strict;
create table memory_revision (
  id text primary key, fact_id text not null, version integer not null,
  op text not null, text text not null, summary text, tags text, evidence text,
  source_raw_id text, reason text, by text not null, replaced_at integer not null,
  superseded_by integer
) strict;
create table memory_link (
  id text primary key not null, from_id text not null, to_id text not null,
  relation text not null, weight real not null, hits integer not null,
  last_fired_at integer not null, decayed_at integer not null,
  created_at integer not null, approved integer not null, surreal integer not null
) strict;
$memoryViewDdl
$memoryScopeDdl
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

Future<void> _seedChainDb(String path) async {
  final at = DateTime(2026, 12, 8, 18, 42).millisecondsSinceEpoch;
  await _sql(path, '''
$_schema
insert into memory_fact
  (id,kind,category,channel,text,salience,created_at,last_seen_at,last_hit_at,
   hits,times_said,revisions,by,status,owner_key,scope,evidence,source_raw_id)
values
  ('f1','episode','event','gist','外婆的生日改到周六在宁波过。',90,$at,$at,$at,
   7,3,2,'model','active','alice','private','[{"rawId":"r1","quote":"改成周六了","source":"USER"}]','r1'),
  ('f2','fact','event','gist','周五原定回宁波给外婆过生日。',75,$at,$at,null,
   2,1,0,'user','active','alice','private','[{"rawId":"r2","quote":"周五打算回宁波","source":"USER"}]','r2'),
  ('f3','fact','person','gist','外婆住在宁波。',60,$at,$at,null,
   0,0,0,'model','active','alice','private',null,null),
  ('other','fact','event','gist','别人的私事。',99,$at,$at,null,
   0,0,0,'model','active','bob','private',null,null);
insert into memory_raw (id,turn_id,role,text,created_at,meta,redacted) values
  ('r1','t1','user','改成周六了，还是在宁波给外婆过生日。',$at,'{"historyOwner":{"personaId":"alice"}}',0),
  ('r2','t2','user','周五打算回宁波，给外婆过生日。',$at,'{"historyOwner":{"personaId":"alice"}}',0);
insert into memory_revision
  (id,fact_id,version,op,text,evidence,by,replaced_at,superseded_by) values
  ('v1','f1',1,'add','原定周五去宁波给外婆过生日。','[{"rawId":"r2","quote":"周五打算回宁波","source":"USER"}]','model',$at,2),
  ('v2','f1',2,'correct','外婆的生日改到周六在宁波过。','[{"rawId":"r1","quote":"改成周六了","source":"USER"}]','model',$at,null),
  ('v3','f2',1,'add','周五原定回宁波给外婆过生日。','[{"rawId":"r2","quote":"周五打算回宁波","source":"USER"}]','model',$at,null);
insert into memory_link
  (id,from_id,to_id,relation,weight,hits,last_fired_at,decayed_at,created_at,approved,surreal) values
  ('l1','f1','f2','same_topic',0.72,4,$at,$at,$at,1,0),
  ('l2','f1','f3','cooccur',0.15,1,$at,$at,$at,0,0),
  ('l3','f1','other','same_topic',0.9,9,$at,$at,$at,1,0),
  ('l4','f1','f1','cooccur',0.5,1,$at,$at,$at,1,0);
''');
}

Future<void> _seedOldViewDb(String path) async {
  await _sql(path, '''
create table memory_fact (
  id text primary key not null, category text not null, text text not null,
  salience real not null, created_at integer not null, last_hit_at integer
) strict;
create table memory_link (
  id text primary key not null, from_id text not null, to_id text not null,
  weight real not null
) strict;
create view v_memory_active as
  select id, category, text, salience, created_at, last_hit_at from memory_fact;
create view v_memory_owners as
  select id, 'alice' as owner_key, 'private' as scope, '' as scope_group,
         1 as trust_score, 0 as conflict_flag, null as prior_texts, null as source_claims
    from memory_fact;
create view v_fact_all as
  select id, category, text, salience, created_at, last_hit_at from memory_fact;
create view v_link_all as select from_id, to_id, weight from memory_link;
insert into memory_fact values ('a','event','旧视图里的记忆。',80,100,200);
insert into memory_fact values ('b','event','另一条旧视图记忆。',70,100,200);
insert into memory_link values ('l','a','b',0.4);
''');
}

MemorySnapshot _snapshotForWidget() => MemorySnapshot(
  facts: [
    MemoryRecord(
      id: 'f1',
      category: 'event',
      text: '外婆的生日改到周六在宁波过。',
      salience: 90,
      createdAt: DateTime(2026, 12, 8, 18, 42),
      lastHitAt: DateTime(2026, 12, 10, 20, 25),
      hits: 7,
      timesSaid: 3,
      revisions: 2,
      by: 'model',
    ),
    MemoryRecord(
      id: 'f2',
      category: 'event',
      text: '周五原定回宁波给外婆过生日。',
      salience: 75,
      createdAt: DateTime(2026, 12, 8, 18, 42),
      hits: 2,
      timesSaid: 1,
      by: 'user',
    ),
    MemoryRecord(
      id: 'f3',
      category: 'person',
      text: '外婆住在宁波。',
      salience: 60,
      createdAt: DateTime(2026, 12, 8, 18, 42),
    ),
  ],
  links: [
    MemoryLinkRecord(
      from: 'f1',
      to: 'f2',
      weight: 0.72,
      relation: 'same_topic',
      hits: 4,
      approved: true,
      createdAt: DateTime(2026, 12, 9),
    ),
    const MemoryLinkRecord(
      from: 'f1',
      to: 'f3',
      weight: 0.15,
      relation: 'cooccur',
      hits: 1,
    ),
  ],
);

void main() {
  group('记忆链路数据层', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('ondra-memory-chain-');
    });

    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('读取真实事实/关联/来源字段，并排除他人、自环和未批准关联', () async {
      final path = '${tmp.path}/ondra.db';
      await _seedChainDb(path);
      final snapshot = await loadMemorySnapshot(dbPath: path, personaId: 'alice');
      expect(snapshot.note, isNull);
      expect(snapshot.facts.map((f) => f.id), ['f1', 'f2', 'f3']);

      final f1 = snapshot.facts.firstWhere((f) => f.id == 'f1');
      expect(f1.hits, 7);
      expect(f1.timesSaid, 3);
      expect(f1.revisions, 2);
      expect(f1.by, 'model');

      expect(snapshot.links, hasLength(1));
      final link = snapshot.links.single;
      expect(link.from, 'f1');
      expect(link.to, 'f2');
      expect(link.relation, 'same_topic');
      expect(link.weight, 0.72);
      expect(link.hits, 4);
      expect(link.approved, isTrue);
      expect(link.surreal, isFalse);
      expect(link.createdAt, isNotNull);
      expect(link.lastFiredAt, isNotNull);

      final history = await loadMemoryHistory(
        'f1',
        dbPath: path,
        personaId: 'alice',
      );
      expect(history.map((v) => v.version), [2, 1]);
      expect(history.first.sources.single.quote, '改成周六了');
      expect(history.first.sources.single.role, 'user');
    });

    test('旧视图缺少统计列与关联详情时降级为基本快照，不把星图判成读不到', () async {
      final path = '${tmp.path}/old.db';
      await _seedOldViewDb(path);
      final snapshot = await loadMemorySnapshot(dbPath: path, personaId: 'alice');
      expect(snapshot.note, isNull);
      expect(snapshot.facts, hasLength(2));
      expect(snapshot.facts.first.hits, 0);
      expect(snapshot.facts.first.by, isEmpty);
      expect(snapshot.links, hasLength(1));
      expect(snapshot.links.single.weight, 0.4);
      expect(snapshot.links.single.relation, isEmpty);
      expect(snapshot.links.single.hits, 0);
    });

    test('链路模型：双向关联、按权重排序、丢弃缺失端点与自环、关系名可读', () {
      final snapshot = MemorySnapshot(
        facts: _snapshotForWidget().facts,
        links: [
          ..._snapshotForWidget().links,
          const MemoryLinkRecord(
            from: 'f2',
            to: 'missing',
            weight: 0.99,
            relation: 'same_topic',
          ),
          const MemoryLinkRecord(from: 'f1', to: 'f1', weight: 1),
          const MemoryLinkRecord(
            from: 'f3',
            to: 'f2',
            weight: 0.9,
            relation: 'custom_relation',
          ),
        ],
      );
      final fromF1 = memoryChainLinks(snapshot, 'f1');
      expect(fromF1.map((e) => e.other.id), ['f2', 'f3']);
      expect(fromF1.map((e) => memoryRelationLabel(e.link.relation)), [
        '同主题',
        '共现',
      ]);
      final fromF3 = memoryChainLinks(snapshot, 'f3');
      expect(fromF3.map((e) => e.other.id), ['f2', 'f1']);
      expect(memoryRelationLabel(fromF3.first.link.relation), 'custom_relation');
      expect(memoryRelationLabel(''), '关联');
      expect(memoryRelationLabel('surreal'), '荒诞联想');
      expect(memoryRelationLabel('continuation'), '事件进展');
      expect(memoryRelationLabel('approved'), '人工批准');
    });
  });

  group('记忆链路界面', () {
    final originalSnapshot = memorySnapshotLoader;
    final originalHistory = memoryHistoryLoader;
    final originalRevisions = memoryRevisions;
    final originalEvents = memoryEventLoader;

    tearDown(() {
      memorySnapshotLoader = originalSnapshot;
      memoryHistoryLoader = originalHistory;
      memoryRevisions = originalRevisions;
      memoryEventLoader = originalEvents;
    });

    Future<void> pumpPage(WidgetTester tester, MemorySnapshot snapshot) async {
      memorySnapshotLoader = () async => snapshot;
      memoryRevisions = () => const Stream<StatusRevision>.empty();
      memoryEventLoader = ({
        required List<String> visibleIds,
        String? personaId,
        String? dbPath,
        bool? eventAnnotationsEnabled,
      }) async => const MemoryEventSnapshot.empty(
        annotationsNote: '事件标注实验开关 event-annotations 关闭：只显示主事件成员与阶段，不读取可选标注。',
      );
      tester.view.physicalSize = const Size(960, 660);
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
    }

    Finder inDialog(Finder matching) => find.descendant(
      of: find.byType(MemoryChainDialog),
      matching: matching,
    );

    testWidgets('从记忆页打开链路：显示原话/关联依据，并能点开相邻事实再返回', (tester) async {
      memoryHistoryLoader = (id) async => switch (id) {
        'f1' => [
          MemoryVersion(
            version: 2,
            text: '外婆的生日改到周六在宁波过。',
            at: DateTime(2026, 12, 10, 20, 25),
            sources: [
              MemorySource(
                role: 'user',
                quote: '改成周六了，还是在宁波给外婆过生日。',
                at: DateTime(2026, 12, 10, 20, 18),
              ),
            ],
          ),
        ],
        'f2' => [
          MemoryVersion(
            version: 1,
            text: '周五原定回宁波给外婆过生日。',
            at: DateTime(2026, 12, 8, 18, 42),
            sources: [
              MemorySource(
                role: 'user',
                quote: '周五打算回宁波，给外婆过生日。',
                at: DateTime(2026, 12, 8, 18, 36),
              ),
            ],
          ),
        ],
        _ => const [],
      };
      await pumpPage(tester, _snapshotForWidget());
      await tester.tap(find.text('记忆链路'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(MemoryChainDialog), findsOneWidget);
      expect(inDialog(find.textContaining('改成周六了')), findsOneWidget);
      expect(inDialog(find.textContaining('当前第 2 版')), findsOneWidget);
      expect(inDialog(find.textContaining('关联依据：同主题')), findsOneWidget);
      expect(inDialog(find.textContaining('权重 72%')), findsOneWidget);
      expect(inDialog(find.textContaining('命中 4 次')), findsOneWidget);
      expect(inDialog(find.textContaining('人工保留')), findsOneWidget);
      expect(inDialog(find.textContaining('关联 2 条')), findsOneWidget);
      expect(inDialog(find.textContaining('命中 7 次')), findsOneWidget);
      expect(inDialog(find.text('返回上一条')), findsNothing);

      await tester.tap(
        inDialog(find.text('周五原定回宁波给外婆过生日。')),
      );
      await tester.pump();
      await tester.pump();
      expect(inDialog(find.textContaining('周五打算回宁波')), findsOneWidget);
      expect(inDialog(find.text('返回上一条')), findsOneWidget);
      expect(inDialog(find.textContaining('关联 1 条')), findsOneWidget);

      await tester.tap(find.text('返回上一条'));
      await tester.pump();
      await tester.pump();
      expect(inDialog(find.textContaining('改成周六了')), findsOneWidget);
      expect(inDialog(find.text('返回上一条')), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('新建对话切换会话时记忆链路弹窗自动关闭', (tester) async {
      await tester.runAsync(personaClient.load);
      expect(personaClient.packs, isNotEmpty, reason: personaClient.error);
      final previousChat = foregroundChat.value;
      final client = ChatClient(
        transport: _SessionTransport('ondra-1'),
        history: MemoryChatHistoryStore(),
        desktopScope: (
          id: 'role-a',
          database: 'test.db',
          emotionDatabase: 'test-emotion.db',
          original: false,
          sessions: () => <String>{},
        ),
      );
      addTearDown(() {
        foregroundChat.value = previousChat;
        client.dispose();
      });
      foregroundChat.value = client;
      expect(currentMemoryPersona, 'role-a');
      expect(currentMemorySessionId, 'ondra-1');
      memoryHistoryLoader = (id) async => const [];
      await pumpPage(tester, _snapshotForWidget());
      await tester.tap(find.text('记忆链路'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MemoryChainDialog), findsOneWidget);

      await client.newConversation();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(MemoryChainDialog), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('空数据时记忆页给出真实空态，不出现记忆链路入口', (tester) async {
      await pumpPage(
        tester,
        const MemorySnapshot(
          facts: [],
          links: [],
          note: '还没有可供本机读取的记忆库；内核第一次收到对话后会创建。',
        ),
      );
      expect(find.text('记忆链路'), findsNothing);
      expect(find.text('读不到记忆'), findsOneWidget);
      expect(
        find.textContaining('还没有可供本机读取的记忆库'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('无关联与无原话时显示真实空态，不伪造链路', (tester) async {
      memoryHistoryLoader = (id) async => id == 'f3'
          ? [
              const MemoryVersion(
                version: 1,
                text: '外婆住在宁波。',
                at: null,
                sources: [],
              ),
            ]
          : throw StateError('history unavailable');
      await pumpPage(
        tester,
        const MemorySnapshot(
          facts: [
            MemoryRecord(
              id: 'f3',
              category: 'person',
              text: '外婆住在宁波。',
              salience: 60,
              createdAt: null,
            ),
          ],
          links: [],
        ),
      );
      await tester.tap(find.text('记忆链路'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        inDialog(find.textContaining('没有关联到别的记忆')),
        findsOneWidget,
      );
      expect(
        inDialog(find.textContaining('当前版本没有可核对的原话')),
        findsOneWidget,
      );
      expect(inDialog(find.text('未回想')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('来源读取失败时链路仍展示本机快照与关联依据', (tester) async {
      memoryHistoryLoader = (_) async => throw StateError('history unavailable');
      await pumpPage(tester, _snapshotForWidget());
      await tester.tap(find.text('记忆链路'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        inDialog(find.textContaining('暂时读不到来源原话')),
        findsOneWidget,
      );
      expect(inDialog(find.textContaining('外婆的生日改到周六')), findsOneWidget);
      expect(inDialog(find.textContaining('关联依据：同主题')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);
  });
}


class _SessionTransport implements DshTransport, ResumableDshTransport {
  _SessionTransport(this._sessionId);

  String? _sessionId;

  @override
  String? get sessionId => _sessionId;

  @override
  bool get isConnected => false;

  @override
  String? get modelConfigError => null;

  @override
  Stream<StepUsage> get usage => const Stream.empty();

  @override
  void resetSession() {
    _sessionId = 'ondra-next';
  }

  @override
  Future<void> connect() async {}

  @override
  Stream<String> send(
    String text, {
    List<ChatAttachment> attachments = const [],
  }) => const Stream.empty();

  @override
  void stop() {}

  @override
  void dispose() {}

  @override
  Future<void> close() async {}
}
