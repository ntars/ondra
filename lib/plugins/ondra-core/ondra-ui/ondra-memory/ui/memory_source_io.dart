import 'dart:convert';
import 'dart:io';

import '../../../../../app/android_native_io.dart' show tryAndroidReadings;
import '../../../../../app/sqlite_cli.dart';
import '../../ondra-chat/ui/chat_client.dart';
import 'memory_types.dart';
import '../../contracts/memory_current.dart';
import '../../contracts/memory_sql.dart';
import '../../../../../app/home_dir.dart';

/// 本机的 `sqlite3` 命令行。解析交给 `app/sqlite_cli.dart`：
/// 从前这里写死 `/usr/bin/sqlite3`，在 Windows 上那是个不存在的路径，
/// 结果整页星图永远空着而且不报错。
String get _sqlite {
  final path = ondraSqliteCli;
  if (path == null) {
    // 抛成 ProcessException 而不是别的类型：下面 `_query` 的调用点已经
    // 按这个类型降级成一条 `note`，不需要再发明一套错误通道。
    throw ProcessException('sqlite3', [], ondraSqliteMissingHint);
  }
  return path;
}

/// 读一次记忆库。
///
/// **为什么用 `sqlite3` 命令行而不是加一个 Dart 的 SQLite 包**：
/// 桌面端已经有一个完整的内核在写这个库，界面只需要读；
/// 引入 `sqlite3` 原生插件要为三个平台各编一份二进制，而这里一次查询
/// 走一个进程几十毫秒就够。等界面需要写库时再换。
Future<MemorySnapshot> loadMemorySnapshot({
  String? dbPath,
  String? personaId,
}) async {
  final db = File(dbPath ?? _memoryPath);
  if (!db.existsSync()) {
    // 本机没有库时不要把平台名写进用户文案；远程内核的数据库也不在
    // 当前设备上。统一说明库何时出现、由谁创建。
    const note =
        '还没有可供本机读取的记忆库；内核第一次收到对话后会创建，'
        '远程内核的数据请到对应设备查看。';
    return const MemorySnapshot(facts: [], links: [], note: note);
  }

  try {
    final owner = personaId ?? currentMemoryPersona;
    if (owner == null) {
      return const MemorySnapshot(facts: [], links: [], note: '等角色就绪后再查看记忆。');
    }
    final factRows = await _query(
      db.path,
      '${activeMemorySql(owner)} order by f.salience desc, f.created_at desc, f.id limit 64',
    );
    final ids = <String>{};
    final uniqueRows = <Map<String, dynamic>>[];
    for (final row in factRows) {
      final id = _text(row['id']);
      if (id.isEmpty || !ids.add(id)) continue;
      uniqueRows.add(row);
    }

    // 额外读数（命中/提及/修订/署名）来自 v_fact_all。旧库或损坏的视图
    // 读不到时保留基本事实，不让整张星图因为一个统计字段变空。
    final metaById = <String, Map<String, dynamic>>{};
    if (ids.isNotEmpty) {
      try {
        final metaRows = await _query(
          db.path,
          'select id, hits, times_said, revisions, by from v_fact_all '
          'where id in (${_inClause(ids)})',
        );
        for (final row in metaRows) {
          final id = _text(row['id']);
          if (id.isNotEmpty) metaById[id] = row;
        }
      } on Object {
        // 旧视图没有这些列：留默认值，星图仍可看。
      }
    }

    final facts = <MemoryRecord>[];
    for (final row in uniqueRows) {
      final id = _text(row['id']);
      final meta = metaById[id];
      facts.add(
        MemoryRecord(
          id: id,
          category: _text(row['category']),
          text: _text(row['text']).trim(),
          // 显著度缺失时按 50 算：把它当天外来客会让节点全缩成一个点。
          salience: _number(row['salience'], 50).clamp(0, 100).toDouble(),
          createdAt: _time(row['created_at']),
          lastHitAt: _time(row['last_hit_at']),
          hits: _int(meta?['hits'], 0),
          timesSaid: _int(meta?['times_said'], 0),
          revisions: _int(meta?['revisions'], 0),
          by: _text(meta?['by']),
        ),
      );
    }

    // 只取两端都在本次可见事实里的关联。以前先 limit 256 再过滤，
    // 已归档记忆之间大量已批准关联把名额占满，活跃的记忆反而没有线
    //（alpha.17 审查：「星图有真实关联却画不出线」）。
    // SQL 过滤让 limit 用在真正会画出来的线上。
    var linkRows = const <Map<String, dynamic>>[];
    if (ids.isNotEmpty) {
      try {
        linkRows = await _query(
          db.path,
          'select from_id, to_id, relation, weight, hits, last_fired_at, '
          'created_at, approved, surreal from v_link_all '
          'where coalesce(approved, 1) = 1 '
          'and from_id in (${_inClause(ids)}) '
          'and to_id in (${_inClause(ids)}) limit 256',
        );
      } on ProcessException {
        // 旧版 v_link_all 只有三列：退回基本关联，不把星图整页判成读不到。
        linkRows = await _query(
          db.path,
          'select from_id, to_id, weight from v_link_all '
          'where from_id in (${_inClause(ids)}) '
          'and to_id in (${_inClause(ids)}) limit 256',
        );
      }
    }

    final links = <MemoryLinkRecord>[];
    for (final row in linkRows) {
      final from = _text(row['from_id']);
      final to = _text(row['to_id']);
      // 端点不在本次取到的事实里就丢掉：画一条指向空处的线是假的。
      if (!ids.contains(from) || !ids.contains(to) || from == to) continue;
      links.add(
        MemoryLinkRecord(
          from: from,
          to: to,
          weight: _number(row['weight'], 0.5),
          relation: _text(row['relation']),
          hits: _int(row['hits'], 0),
          approved: _flag(row['approved'], true),
          surreal: _flag(row['surreal'], false),
          createdAt: _time(row['created_at']),
          lastFiredAt: _time(row['last_fired_at']),
        ),
      );
    }

    return MemorySnapshot(facts: facts, links: links);
  } on ProcessException catch (e) {
    return MemorySnapshot(
      facts: const [],
      links: const [],
      note: e.message.contains('no such table: v_memory_owners')
          ? '旧记忆需要先由本机内核核对角色归属。'
          : '读不到记忆库：$e'.replaceFirst('ProcessException: ', ''),
    );
  }
}

/// 点开详情才查版本。引文必须仍在原话中，说话人、归属与撤回状态也要吻合。
/// 公开的是事实本身，公开条目附带的私聊证据只显示给原角色。
Future<List<MemoryVersion>> loadMemoryHistory(
  String id, {
  String? personaId,
  String? dbPath,
}) async {
  final owner = personaId ?? currentMemoryPersona;
  if (owner == null) return const [];
  final rows = await _query(dbPath ?? _memoryPath, '''
with visible as (${activeMemorySql(owner)} and f.id = ${_quote(id)}),
history as (
  select coalesce(v.version, 1) as version,
         coalesce(v.text, f.text) as body,
         coalesce(v.replaced_at, f.created_at) as at,
         o.owner_key, v.evidence, v.source_raw_id
    from visible f join v_memory_owners o on f.id = o.id
    left join v_memory_versions v on v.fact_id = f.id
),
citations as (
  select h.*,
         case when e.type = 'object' then json_extract(e.value,'\$.rawId')
              when e.key is null then h.source_raw_id end as raw_id,
         case when e.type = 'object' then json_extract(e.value,'\$.quote')
              when e.key is null then h.body end as quote,
         case when e.type = 'object' then json_extract(e.value,'\$.source') end as speaker,
         e.key as position
  from history h left join json_each(
    case when json_valid(h.evidence) then h.evidence else '[]' end
  ) e
)
select c.version, c.body, c.at, r.role, r.created_at,
       case when r.id is not null then c.quote end as quote
from citations c left join v_memory_sources r
  on r.id = c.raw_id and r.redacted = 0 and length(c.quote)>0 and instr(r.text, c.quote)>0
  and (c.position is null or c.speaker = case r.role
       when 'user' then 'USER' when 'assistant' then 'SELF'
       when 'tool' then 'TOOL' when 'action' then 'ACT' end)
  and coalesce(case when json_valid(r.meta) then json_extract(r.meta, '\$.historyOwner.personaId') end,
               c.owner_key) = ${_quote(owner)}
order by c.version desc, c.position
''');
  final versions = <int, MemoryVersion>{};
  for (final row in rows) {
    final number = (row['version'] as num).toInt();
    final v = versions.putIfAbsent(
      number,
      () => MemoryVersion(
        version: number,
        text: _text(row['body']),
        at: _time(row['at']),
        sources: [],
      ),
    );
    if (row['quote'] case final String quote) {
      v.sources.add(
        MemorySource(
          role: _text(row['role']),
          quote: quote,
          at: _time(row['created_at']),
        ),
      );
    }
  }
  return versions.values.toList();
}

String get _memoryPath =>
    chatClient.desktopScope?.database ?? '$ondraUserHome/.ondra/user/ondra.db';

/// 跑一条查询，把 `-json` 输出解析成行列表。
///
/// `-readonly` 在 WAL 模式下需要能打开 `-wal`/`-shm`：内核进程活着时
/// 这两个文件被锁，会报 CANTOPEN(14)（2026-11-21 真机复现：「读不到
/// 记忆库」）。此时退回 URI 只读——宁可少一条刚落盘的，也不显示成
/// 「读不到记忆库」。
Future<List<Map<String, dynamic>>> _query(String dbPath, String sql) async {
  if (Platform.isAndroid) {
    final rows = await tryAndroidReadings(dbPath, sql);
    if (rows != null) return rows;
  }
  var result = await Process.run(
    _sqlite,
    ['-readonly', '-json', dbPath, sql],
    // sqlite3 的 JSON 输出是 UTF-8；Windows 上不指定就是系统编码
    //（代码页 936），中文记忆直接乱码（alpha.2 审查第 20 项）。
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (result.exitCode != 0) {
    result = await Process.run(
      _sqlite,
      ['-json', 'file:$dbPath?mode=ro', sql],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
  }
  if (result.exitCode != 0) {
    throw ProcessException(
      _sqlite,
      const [],
      '${result.stderr}'.trim().isEmpty
          ? 'exit ${result.exitCode}'
          : '${result.stderr}'.trim(),
      result.exitCode,
    );
  }
  final text = '${result.stdout}'.trim();
  // 零行时 sqlite3 输出空串，不是 `[]`。
  if (text.isEmpty) return const [];
  final decoded = jsonDecode(text);
  if (decoded is! List) return const [];
  return [
    for (final row in decoded)
      if (row is Map) row.cast<String, dynamic>(),
  ];
}

String _text(Object? value) =>
    value is String ? value : (value?.toString() ?? '');

/// SQLite 字符串字面量：只接受来自数据库 id 的文本，仍转义单引号。
String _quote(String value) => "'${value.replaceAll("'", "''")}'";

String _inClause(Iterable<String> values) =>
    values.isEmpty ? "''" : values.map(_quote).join(',');

double _number(Object? value, double fallback) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? fallback;
  return fallback;
}

int _int(Object? value, int fallback) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

bool _flag(Object? value, bool fallback) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final text = value.trim().toLowerCase();
    if (text == '1' || text == 'true') return true;
    if (text == '0' || text == 'false') return false;
  }
  return fallback;
}

/// `created_at` 存的是毫秒时间戳（内核算完再写），也见过 ISO 串。
DateTime? _time(Object? value) {
  if (value is num) {
    final ms = value.toInt();
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  if (value is String) {
    final parsedInt = int.tryParse(value);
    if (parsedInt != null) {
      return DateTime.fromMillisecondsSinceEpoch(parsedInt);
    }
    return DateTime.tryParse(value);
  }
  return null;
}
