import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/memory_views.dart';

import 'package:ondra/app/home_dir_io.dart';
import 'package:ondra/app/sqlite_cli.dart';
import 'package:ondra/app/kernel_status.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-backup/ui/backup_actions.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/contracts/backup_model.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_source_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_types.dart';

/// 状态面板读数的真目录测试。
///
/// 每个用例在临时目录里造一个 `~/.ondra`：建库、放会话文件、写三份日志。
/// 断言的是「读到的数字是不是文件里真的有的那些」——这一页的全部价值在于
/// 它说的是真话，所以测试也只能对着真文件说。
void main() {
  late Directory tmp;
  final now = DateTime(2026, 11, 17, 21, 30);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ondra-status-test-');
    backupOverviewLoader = () async => BackupOverview.empty;
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('空闲、读库与共享内存不触发检查，WAL 连写合并，日志原子替换也能发现', () async {
    final root = '${tmp.path}/.ondra';
    final db = await File('$root/user/ondra.db').create(recursive: true);
    final log = await File('$root/logs/window.log').create(recursive: true);
    final wal = File('${db.path}-wal');
    final outer = Zone.current;
    var probes = 0;
    await IOOverrides.runZoned(
      () async {
        final seen = <StatusRevision>[];
        var next = Completer<StatusRevision>();
        final sub = watchStatusRevisions(home: tmp.path).listen((value) {
          seen.add(value);
          if (!next.isCompleted) next.complete(value);
        });
        addTearDown(sub.cancel);
        Future<StatusRevision> change() =>
            next.future.timeout(const Duration(seconds: 10));
        final start = await change();
        // macOS FSEvents 会把 watch 之前不久的文件变化补发进流（Dart 文档明确
        // 提示）。等这些迟到事件真正结算完，再记录基线，避免把启动补发误算成
        // 空闲期间多读了一次库。按 probe 静止 1 秒作为条件，而不是固定等待。
        var lastProbe = probes;
        var quietTicks = 0;
        final settleDeadline = DateTime.now().add(const Duration(seconds: 12));
        while (quietTicks < 20) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          if (probes != lastProbe) {
            lastProbe = probes;
            quietTicks = 0;
          } else {
            quietTicks++;
          }
          if (DateTime.now().isAfter(settleDeadline)) {
            fail('状态监听在启动补发事件后仍未静止（probes=$probes）');
          }
        }
        final initial = probes;
        expect(initial, greaterThan(0));
        await db.readAsBytes();
        await File('${db.path}-shm').writeAsString('lock');
        await File('$root/logs/other.log').writeAsString('noise');
        await Future<void>.delayed(const Duration(milliseconds: 1150));
        expect(probes, initial);
        expect(seen, [start]);

        next = Completer<StatusRevision>();
        // 连续四次同步追加，确保这组 WAL 写入确实落在同一个防抖窗口里，
        // 不被调度延迟拆成多批。
        for (var i = 0; i < 4; i++) {
          wal.writeAsStringSync('commit', mode: FileMode.append);
        }
        final committed = await change();
        expect(committed.database, isNot(start.database));
        expect(committed.files, start.files);
        expect(probes, initial + 1);
        next = Completer<StatusRevision>();
        final temp = await File('${log.path}.tmp').writeAsString('event');
        await temp.rename(log.path);
        final replaced = await change();
        expect(replaced.database, committed.database);
        expect(replaced.files, isNot(start.files));

        next = Completer<StatusRevision>();
        await wal.delete();
        expect((await change()).database, start.database);
        expect(seen, hasLength(4));
        await log.writeAsString('pending');
        await sub.cancel();
        final stopped = probes;
        await wal.writeAsString('after cancel');
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(probes, stopped);
      },
      stat: (path) {
        if (path.endsWith('/ondra.db')) probes++;
        return outer.run(() => FileStat.stat(path));
      },
    );
  });

  test('目录延迟创建、同项目的新会话、快照清单和替换目录都能继续监听', () async {
    final root = '${tmp.path}/.ondra';
    final project = '$root/dsh/sessions/project';
    StreamIterator<StatusRevision> subscribe() =>
        StreamIterator(watchStatusRevisions(home: tmp.path));
    var updates = subscribe();
    addTearDown(() => updates.cancel());
    Future<StatusRevision> next() async {
      expect(
        await updates.moveNext().timeout(const Duration(seconds: 10)),
        isTrue,
      );
      return updates.current;
    }

    expect((await next()).sessions, 0);
    await File('$project/a/session.v4.jsonl').create(recursive: true);
    expect((await next()).sessions, 1);
    await File('$project/b/session.v4.jsonl').create(recursive: true);
    final both = await next();
    expect(both.sessions, 2);
    final dir = await Directory('$root/backups/snapshots/one')
        .create(recursive: true);
    final pending = await next();
    expect(pending.backups, isNot(both.backups));
    await File('${dir.path}/manifest.json').writeAsString('{}');
    expect((await next()).backups, isNot(pending.backups));

    // Windows 的目录句柄会阻止改名，在该平台模拟切走期间的替换。
    if (Platform.isWindows) await updates.cancel();
    await Directory('$root/dsh/sessions').rename('$root/dsh/old');
    await File('$project/c/session.v4.jsonl').create(recursive: true);
    if (Platform.isWindows) updates = subscribe();
    expect((await next()).sessions, 1);
    await File('$project/c/session.v4.jsonl').delete();
    expect((await next()).sessions, 0);
    await updates.cancel();
  });

  test('内核接入后不再订阅数据库文件，分开刷新情绪和记忆，断开后恢复文件通知', () async {
    final db = '${tmp.path}/.ondra/user/ondra.db';
    await _seedDb(db, now: now);
    final events = KernelStatus()..setAvailable(true);
    addTearDown(events.dispose);
    var backups = 0;
    backupOverviewLoader = () async {
      backups++;
      return BackupOverview.empty;
    };
    final versions = StreamIterator(
      watchStatusRevisions(home: tmp.path, events: events),
    );
    addTearDown(versions.cancel);
    Future<StatusRevision> next() async {
      expect(
        await versions.moveNext().timeout(const Duration(seconds: 10)),
        isTrue,
      );
      return versions.current;
    }

    final first = await next();
    expect(first.database, isNull);
    final start = await loadStatus(home: tmp.path, revision: first);
    expect(start.raws, 3);
    expect(start.emotion, isNull);
    await _runSql(db, """
      insert into memory_raw (id,turn_id,role,text,created_at)
        values ('late','t','user','later',1);
      create view v_emotion_current as select 0.3 pleasure, 0.2 arousal,
        0.1 dominance, 0.5 mood, 46 energy, 0.2 tension, '[]' labels, 1 updated_at;
    """);
    // 两处已真实写入。只通知情绪时，记忆值仍来自上一份快照。
    await Future<void>.delayed(const Duration(milliseconds: 260));
    events.receive(['relationship']);
    events.receive(['emotion']);
    final mood = await next();
    expect(mood.emotion, first.emotion + 1);
    expect(mood.memory, first.memory);
    final emotional = await loadStatus(
      home: tmp.path,
      revision: mood,
      previous: start,
    );
    expect(emotional.emotion?.energy, 46);
    expect(emotional.raws, 3);
    expect(emotional.metrics, same(start.metrics));
    await _runSql(db, 'drop view v_emotion_current;');
    events.receive(['memory']);
    final more = await next();
    final remembered = await loadStatus(
      home: tmp.path,
      revision: more,
      previous: emotional,
    );
    expect(remembered.raws, 4);
    expect(remembered.emotion, same(emotional.emotion));
    expect(backups, 1);
    events.setAvailable(false);
    final fallback = await next();
    expect(fallback.database, isNotNull);
    await File('$db-wal').writeAsString('changed');
    expect((await next()).database, isNot(fallback.database));
    events.setAvailable(true);
    expect((await next()).database, isNull);
    await versions.cancel();
  });

  test('星图无推送时跟踪数据库，恢复后忽略文件、关系和情绪变化', () async {
    final root = '${tmp.path}/.ondra';
    final db = await File('$root/user/ondra.db').create(recursive: true);
    final log = await File('$root/logs/window.log').create(recursive: true);
    final events = KernelStatus();
    addTearDown(events.dispose);
    final updates = StreamIterator(
      watchStatusRevisions(home: tmp.path, events: events, memoryOnly: true),
    );
    addTearDown(updates.cancel);
    Future<StatusRevision> next() async {
      expect(
        await updates.moveNext().timeout(const Duration(seconds: 10)),
        isTrue,
      );
      return updates.current;
    }

    final before = await next();
    expect(before.database, isNotNull);
    await log.writeAsString('unrelated');
    await File('${db.path}-wal').writeAsString('update');
    final changed = await next();
    expect(changed.database, isNot(before.database));
    expect(changed.files, before.files);
    events.setAvailable(true);
    final active = await next();
    expect(active.database, isNull);
    await db.writeAsString('unrelated');
    events.receive(['relationship', 'emotion']);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    events.receive(['memory']);
    final memory = await next();
    expect(memory.memory, active.memory + 1);
    expect(memory.emotion, active.emotion);
    events.setAvailable(false);
    final fallback = await next();
    await db.writeAsString('next change');
    expect((await next()).database, isNot(fallback.database));
    await updates.cancel();
  });

  test('没有库时如实说没有，不报错', () async {
    final snap = await loadStatus(now: () => now, home: tmp.path);
    expect(snap.facts, 0);
    expect(snap.note, contains('还没有记忆库'));
    // 三行监测源仍然在：没有数据不等于没有这条通道。
    expect(snap.sources.length, 3);
    expect(snap.sources.every((s) => s.count == 0), isTrue);
  });

  test('接入状态来自对话连接，不依赖特定网关或记忆库是否存在', () async {
    chatClient.useTransport(_ConnectedTransport());
    addTearDown(() {
      chatClient.stop();
      chatClient.useTransport(const UnavailableTransport());
    });
    await chatClient.connect();
    var snap = await loadStatus(home: tmp.path);
    expect(snap.kernelOnline, isTrue);
    expect(snap.kernelDetail, '对话内核已连接');
    chatClient.useTransport(const UnavailableTransport());
    snap = await loadStatus(home: tmp.path);
    expect(snap.kernelOnline, isFalse);
  });

  test('读得出记忆、今日活跃与沉淀率', () async {
    await _seedDb('${tmp.path}/.ondra/user/ondra.db', now: now);
    final snap = await loadStatus(now: () => now, home: tmp.path);

    expect(snap.facts, 2);
    expect(snap.raws, 3);
    expect(snap.links, 1);
    expect(snap.rawsLastDay, 2, reason: '三条原文里两条在 24 小时内');
    expect(snap.sinkRate, '67%', reason: '2 / 3');
    expect(snap.metrics.length, 4);
    expect(snap.metrics.first.value, '2 条');
    // 两条事实措辞不同：没有重样。
    expect(snap.metrics[2].label, '重复度');
    expect(snap.metrics[2].value, '2 条 / 2 件');
    expect(snap.metrics[2].hint, contains('没有重样'));
  });

  test('跨角色同文不重复，沉淀统计所有版本且按原话去重', () async {
    final db = '${tmp.path}/.ondra/user/ondra.db';
    await _seedDb(db, now: now);
    await _runSql(db, '''
$upgradeMemoryFixtureDdl
update memory_fact set owner_key='alice',source_raw_id='r-1';
update memory_fact set owner_key='bob',text='用户名叫小林。',source_raw_id=null where id='m-2';
insert into memory_revision(id,fact_id,version,op,text,source_raw_id,evidence,by,replaced_at,superseded_by)
 values ('v1','m-1',1,'add','早先说法','r-3','[{"rawId":"r-3"}]','model',10,2),
        ('v2','m-1',2,'correct','用户名叫小林。','r-1','[{"rawId":"r-1"},{"rawId":"r-2"}]','model',20,null);
''');
    final snap = await loadStatus(now: () => now, home: tmp.path);
    expect(snap.metrics[2].value, '2 条 / 2 件');
    expect(snap.sinkRate, '100%');
    await _runSql(db, "update memory_raw set redacted=1 where id='r-2';");
    final revised = await loadStatus(now: () => now, home: tmp.path);
    expect(revised.sinkRate, '67%');
  });

  test('重复度分开数「几条事实」和「几件不同的事」', () async {
    await _seedDb('${tmp.path}/.ondra/user/ondra.db', now: now);
    // 同一条事实换一次措辞就多一行；`count(*)` 涨到 3，而实际知道的还是 2 件。
    final at = now.millisecondsSinceEpoch;
    await _runSql('${tmp.path}/.ondra/user/ondra.db', '''
insert into memory_fact (id, kind, category, channel, text, created_at)
  values ('m-3','fact','person','gist','用户名叫小林。',$at);
''');

    final snap = await loadStatus(now: () => now, home: tmp.path);
    final dup = snap.metrics.firstWhere((m) => m.label == '重复度');
    expect(dup.value, '3 条 / 2 件');
    expect(dup.hint, contains('1 条在重复'));
    // 轨道画的是「重复占多少」：3 条里 1 条重复 ≈ 三分之一。
    expect(dup.ratio, closeTo(1 / 3, 0.01));
  });

  test('会话与插件条目按目录真数', () async {
    await _seedDb('${tmp.path}/.ondra/user/ondra.db', now: now);
    final session = Directory('${tmp.path}/.ondra/dsh/sessions/proj/s1');
    await session.create(recursive: true);
    await File('${session.path}/session.v4.jsonl').writeAsString('{}\n');

    final patch = File(
      '${tmp.path}/.ondra/dsh/profiles/ondra/cordis.patch.yml',
    );
    await patch.parent.create(recursive: true);
    await patch.writeAsString('''
plugins:
  - id: ondra-identity
  - id: ondra-memory-core
  # - id: ondra-store-memory
''');

    final snap = await loadStatus(now: () => now, home: tmp.path);
    expect(snap.sessions, 1);
    expect(snap.plugins, 2, reason: '注释掉的那条不算在装配里');
  });

  test('三份日志各算一条源，字节数与最近时间都是真的', () async {
    await _seedDb('${tmp.path}/.ondra/user/ondra.db', now: now);
    final logs = Directory('${tmp.path}/.ondra/logs');
    await logs.create(recursive: true);
    await File('${logs.path}/ondra-code.log').writeAsString('x' * 2048);
    await File('${logs.path}/window.log').writeAsString('y' * 16);

    final snap = await loadStatus(now: () => now, home: tmp.path);
    final plugin = snap.sources.firstWhere((s) => s.label == '插件事件');
    final system = snap.sources.firstWhere((s) => s.label == '系统事件');

    expect(plugin.count, 2048);
    expect(plugin.unit, 'B');
    expect(plugin.online, isTrue, reason: '刚写的文件，24 小时内');
    expect(system.count, 16);
  });

  test('启动体检：从日志尾部取窗口内的告警，同因只留一条', () async {
    await _seedDb('${tmp.path}/.ondra/user/ondra.db', now: now);
    final logs = Directory('${tmp.path}/.ondra/logs');
    await logs.create(recursive: true);
    final stamp = '${now.year.toString().padLeft(4, '0')}-11-17 21:16:25';
    final log = [
      '$stamp INFO  [ondra.store-sqlite] 存储就绪',
      '$stamp WARN  [ondra.memory-pool] 没有可用存储端口（store 与 memory 都缺席）：池归属无处可放',
      '$stamp WARN  [ondra.memory-pool] 没有可用存储端口（store 与 memory 都缺席）：八池服务转不可用',
      '$stamp ERROR [ondra.persona-loader] 出厂人设不在位',
      '2026-11-16 09:00:00 WARN  [ondra.stale] 这是上一次启动的，不该算进来',
    ].join('\n');
    await File('${logs.path}/ondra-code.log').writeAsString(log);

    final snap = await loadStatus(now: () => now, home: tmp.path);
    expect(snap.bootWarnings, 2);
    expect(snap.bootErrors, 1);
    // 同一个插件同一件事的两句话合并成一条；错误排最前。
    expect(snap.bootIssues.first.scope, 'ondra.persona-loader');
    expect(snap.bootIssues.first.isError, isTrue);
    expect(snap.bootIssues.length, 2);
    expect(snap.bootClean, isFalse);
  });

  test('切换时已发出的情绪读取归原会话，新角色无情绪库时不借用原角色的情绪', () async {
    final shared = '${tmp.path}/.ondra/user/ondra.db';
    final other = File(
      '${tmp.path}/.ondra/user/desktop-roles/role-second/user/emotion.db',
    );
    await _seedDb(shared, now: now);
    await other.parent.create(recursive: true);
    for (final (db, energy) in [(shared, 16), (other.path, 92)]) {
      await _runSql(db, '''
create view v_emotion_current as select 0.6 pleasure, 0.5 arousal,
  0.2 dominance, 0.3 mood, $energy energy, 0.4 tension, '[]' labels,
  ${now.millisecondsSinceEpoch} updated_at;
''');
    }
    final saved = chatClient;
    ChatClient client(String id) => ChatClient(
      desktopScope: (
        id: id,
        database: shared,
        emotionDatabase: id == 'first' ? shared : other.path,
        original: id == 'first',
        sessions: () => <String>{},
      ),
    );
    final first = client('first');
    final second = client('second');
    debugSetMobileHomeForTest(tmp.path);
    addTearDown(() {
      foregroundChat.value = saved;
      debugSetMobileHomeForTest(null);
      first.dispose();
      second.dispose();
    });
    foregroundChat.value = first;
    final a = loadStatus(now: () => now);
    foregroundChat.value = second;
    final b = loadStatus(now: () => now);
    expect((await a).emotion?.energy, 16);
    expect((await b).emotion?.energy, 92);
    await other.delete();
    expect((await loadStatus(now: () => now)).emotion, isNull);
    expect(other.existsSync(), isFalse);
    foregroundChat.value = first;
    expect((await loadStatus(now: () => now)).emotion?.energy, 16);
  });

  test('情绪表有值就出读数，零行时给的是空而不是 0', () async {
    await _seedDb('${tmp.path}/.ondra/user/ondra.db', now: now);
    var snap = await loadStatus(now: () => now, home: tmp.path);
    expect(snap.emotion, isNull);

    // 种子照内核真实的 `AXIS_SPEC` 六轴写，不是早先那套 valence/arousal 两轴。
    await _runSql('${tmp.path}/.ondra/user/ondra.db', '''
create table emotion_state (
  id text primary key not null, axes text not null, labels text not null,
  hormones text not null, dynamic text not null default '[]',
  temperament text not null, settled_at integer not null, updated_at integer not null
) strict;
create view v_emotion_current as
select json_extract(axes,'\$.pleasure') as pleasure, json_extract(axes,'\$.arousal') as arousal,
       json_extract(axes,'\$.dominance') as dominance, json_extract(axes,'\$.mood') as mood,
       json_extract(axes,'\$.energy') as energy, json_extract(axes,'\$.tension') as tension,
       labels, updated_at
  from emotion_state order by updated_at desc limit 1;
insert into emotion_state (id, axes, labels, hormones, temperament, settled_at, updated_at)
values ('main', '{"pleasure":0.35,"arousal":0.7,"dominance":0.42,"mood":0.48,"energy":73,"tension":0.26}', '["有点低落"]', '{}', 'calm', ${now.millisecondsSinceEpoch}, ${now.millisecondsSinceEpoch});
''');

    snap = await loadStatus(now: () => now, home: tmp.path);
    expect(snap.emotion, isNotNull);
    // 六条轴逐条对：少验一条，页面上错的那条就没人管。
    expect(snap.emotion!.pleasure, closeTo(0.35, 0.001));
    expect(snap.emotion!.arousal, closeTo(0.7, 0.001));
    expect(snap.emotion!.dominance, closeTo(0.42, 0.001));
    expect(snap.emotion!.mood, closeTo(0.48, 0.001));
    expect(snap.emotion!.energy, closeTo(73, 0.001));
    expect(snap.emotion!.tension, closeTo(0.26, 0.001));
    // labels 是数组时（旧版序列化）原样当名字用。
    expect(snap.emotion!.label, '有点低落');
  });

  test('标签列是「名字→强度」映射时，取最重的那种并译成中文', () async {
    final now = DateTime(2026, 12, 2, 13, 11);
    await _seedDb('${tmp.path}/.ondra/user/ondra.db', now: now);
    await _runSql('${tmp.path}/.ondra/user/ondra.db', '''
create table emotion_state (
  id text primary key not null, axes text not null, labels text not null,
  hormones text not null, dynamic text not null default '[]',
  temperament text not null, settled_at integer not null, updated_at integer not null
) strict;
create view v_emotion_current as
select json_extract(axes,'\$.pleasure') as pleasure, json_extract(axes,'\$.arousal') as arousal,
       json_extract(axes,'\$.dominance') as dominance, json_extract(axes,'\$.mood') as mood,
       json_extract(axes,'\$.energy') as energy, json_extract(axes,'\$.tension') as tension,
       labels, updated_at
  from emotion_state order by updated_at desc limit 1;
''');

    Future<String> labelOf(String labels) async {
      await _runSql('${tmp.path}/.ondra/user/ondra.db', '''
delete from emotion_state;
insert into emotion_state (id, axes, labels, hormones, temperament, settled_at, updated_at)
values ('main', '{"pleasure":0.5,"arousal":0.45,"dominance":0.5,"mood":0.5,"energy":60,"tension":0}', '$labels', '{}', 'calm', ${now.millisecondsSinceEpoch}, ${now.millisecondsSinceEpoch});
''');
      final snap = await loadStatus(now: () => now, home: tmp.path);
      return snap.emotion!.label;
    }

    // 库里真实存的就是这种映射：{"joy":0,"hurt":0.048,"anxiety":0.036,…}。
    // 早先取「第一个非空值」，会取到数字 0，副标题显示成「0 · 13:11」。
    expect(
      await labelOf('{"joy":0,"hurt":0.32,"anxiety":0.05,"bored":0}'),
      '委屈',
    );
    // 强度全 0：那一刻没有情绪，不是「有情绪叫 0」。
    expect(await labelOf('{"joy":0,"anger":0,"sadness":0}'), '');
    // 不认识的键不编中文名，原样给键名——编一个名字比不显示更糟。
    expect(await labelOf('{"nostalgia":0.4}'), 'nostalgia');
  });
}

class _ConnectedTransport implements DshTransport {
  @override
  bool get isConnected => true;
  @override
  String? get modelConfigError => null;
  @override
  void dispose() {}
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
  Future<void> close() async {}

  @override
  void resetSession() {}

  @override
  Stream<StepUsage> get usage => const Stream.empty();
}

Future<void> _seedDb(String dbPath, {required DateTime now}) async {
  await Directory(File(dbPath).parent.path).create(recursive: true);
  final at = now.millisecondsSinceEpoch;
  final old = now.subtract(const Duration(days: 3)).millisecondsSinceEpoch;

  await _runSql(dbPath, '''
create table memory_fact (
  id text primary key not null, kind text not null, category text not null,
  channel text not null, text text not null, summary text, subject text,
  salience real not null default 50, arousal real not null default 0.5,
  stability_hours real not null default 24, stability_mult real not null default 1,
  times_said integer not null default 0, hits integer not null default 0,
  revisions integer not null default 0, created_at integer not null,
  last_seen_at integer not null default 0, last_hit_at integer,
  archived integer not null default 0, sealed integer not null default 0,
  source_raw_id text, old_text text, evidence text,
  $memoryFactNewColumns
  tags text
) strict;
create table memory_raw (
  id text primary key not null, turn_id text not null, role text not null,
  text text not null, created_at integer not null, meta text
) strict;
create table memory_link (
  id text primary key not null, from_id text not null, to_id text not null,
  relation text not null, weight real not null, hits integer not null default 0,
  last_fired_at integer not null default 0, decayed_at integer not null default 0,
  created_at integer not null default 0, approved integer not null default 1,
  surreal integer not null default 0
) strict;
$memoryViewDdl
insert into memory_fact (id, kind, category, channel, text, created_at)
  values ('m-1','fact','person','gist','用户名叫小林。',$at);
insert into memory_fact (id, kind, category, channel, text, created_at)
  values ('m-2','fact','person','gist','小林在做空谷。',$at);
update memory_fact set source_raw_id='r-1' where id='m-1';
update memory_fact set source_raw_id='r-2' where id='m-2';
insert into memory_raw (id, turn_id, role, text, created_at) values ('r-1','t','user','a',$at);
insert into memory_raw (id, turn_id, role, text, created_at) values ('r-2','t','assistant','b',$at);
insert into memory_raw (id, turn_id, role, text, created_at) values ('r-3','t0','user','c',$old);
insert into memory_link (id, from_id, to_id, relation, weight) values ('l-1','m-1','m-2','related',0.8);
''');
}

String get _sqliteCli =>
    ondraSqliteCli ?? (throw StateError('缺少 sqlite3 命令行工具：状态面板真库测试需要它'));

Future<void> _runSql(String dbPath, String sql) async {
  final p = await Process.start(_sqliteCli, [dbPath]);
  p.stdin.write(sql);
  await p.stdin.close();
  final code = await p.exitCode;
  if (code != 0) {
    final err = await p.stderr.transform(utf8.decoder).join();
    throw StateError('SQL 失败：$err');
  }
}
