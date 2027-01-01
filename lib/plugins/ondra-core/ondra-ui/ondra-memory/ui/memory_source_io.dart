import 'dart:convert';
import 'dart:io';

import '../../../../../app/android_native_io.dart' show tryAndroidReadings;
import '../../../../../app/sqlite_cli.dart';
import '../../ondra-chat/ui/chat_client.dart';
import 'memory_types.dart';
import '../../contracts/memory_current.dart';
import '../../contracts/memory_sql.dart';
import '../../ondra-settings/ui/profile_config.dart';
import 'memory_event_model.dart';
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

/// 读当前角色可见快照里的事件成员/阶段链。
///
/// 只查 `v_event_members` / `v_event_member_annotations` 两张只读视图，
/// 并按 `visibleIds`（当前星图快照里的可见事实）过滤；同事件的其他角色、
/// 其他会话、已归档/删除/超出快照的成员只计数，不返回 id 或正文。
/// `event-annotations` 开关关闭时只显示主事件成员与阶段，不读取可选标注；
/// 旧库缺视图/表/列时返回可读说明，不抛错。
Future<MemoryEventSnapshot> loadMemoryEventSnapshot({
  required List<String> visibleIds,
  String? personaId,
  String? dbPath,
  bool? eventAnnotationsEnabled,
}) async {
  final annotationsEnabled =
      eventAnnotationsEnabled ?? _eventAnnotationsEnabled();
  String? annotationsNote;
  if (!annotationsEnabled) {
    annotationsNote =
        '事件标注实验开关 event-annotations 关闭：只显示主事件成员与阶段，不读取可选标注。';
  }
  final db = File(dbPath ?? _memoryPath);
  if (!db.existsSync()) {
    return MemoryEventSnapshot.empty(
      note: '还没有可供本机读取的记忆库；内核第一次收到对话后会创建。',
      annotationsEnabled: annotationsEnabled,
      annotationsNote: annotationsNote,
    );
  }
  final owner = personaId ?? currentMemoryPersona;
  if (owner == null) {
    return MemoryEventSnapshot.empty(
      note: '等角色就绪后再查看事件阶段。',
      annotationsEnabled: annotationsEnabled,
      annotationsNote: annotationsNote,
    );
  }
  final ids = <String>{
    for (final id in visibleIds)
      if (id.trim().isNotEmpty) id.trim(),
  };
  if (ids.isEmpty) {
    return MemoryEventSnapshot.empty(
      annotationsEnabled: annotationsEnabled,
      annotationsNote: annotationsNote,
    );
  }

  try {
    var withPrimary = true;
    List<Map<String, dynamic>> memberRows;
    List<Map<String, dynamic>> eventRows = const [];
    Future<List<Map<String, dynamic>>> readMembers({
      required bool withPrimaryColumn,
      required bool byFact,
      required Set<String> keys,
    }) {
      final columns =
          'fact_id, version_id, event_id, owner_key, session_id, stage, at, ordinal'
          '${withPrimaryColumn ? ', is_primary' : ''}';
      final filter = byFact
          ? 'fact_id in (${_inClause(keys)})'
          : 'event_id in (${_inClause(keys)})';
      return _query(
        db.path,
        'select $columns from v_event_members '
        'where owner_key = ${_quote(owner)} and $filter '
        'order by event_id, at, ordinal, fact_id',
      );
    }

    try {
      memberRows = await readMembers(
        withPrimaryColumn: true,
        byFact: true,
        keys: ids,
      );
    } on ProcessException catch (error) {
      if (error.message.contains('no such column') &&
          error.message.contains('is_primary')) {
        withPrimary = false;
        memberRows = await readMembers(
          withPrimaryColumn: false,
          byFact: true,
          keys: ids,
        );
      } else {
        rethrow;
      }
    }

    final eventSessions = <String, String>{};
    var malformed = 0;
    final visibleRaw = <String, List<_RawEventMember>>{};
    final eventIds = <String>{};
    for (final row in memberRows) {
      final factId = _text(row['fact_id']);
      final eventId = _text(row['event_id']);
      final sessionId = _text(row['session_id']);
      if (factId.isEmpty || eventId.isEmpty || !ids.contains(factId)) {
        malformed += 1;
        continue;
      }
      final existing = eventSessions[eventId];
      if (existing != null && existing != sessionId) {
        // 同一事件混入不同会话是坏数据：跳过冲突行，不把两个会话拼成一条链。
        malformed += 1;
        continue;
      }
      eventSessions[eventId] = sessionId;
      eventIds.add(eventId);
      visibleRaw.putIfAbsent(factId, () => []).add(
        _RawEventMember(
          factId: factId,
          eventId: eventId,
          sessionId: sessionId,
          stage: _text(row['stage']),
          at: _time(row['at']),
          ordinal: _int(row['ordinal'], 0),
          isPrimary: withPrimary ? _flag(row['is_primary'], false) : false,
        ),
      );
    }
    final legacyNote = withPrimary
        ? null
        : '旧版事件视图缺少主事件标记（is_primary），已按时间与事件顺序推导主事件；内核更新并重启后会重建视图。';
    String? combinedNote(int bad) {
      final notes = <String>[];
      if (legacyNote != null) notes.add(legacyNote);
      if (bad > 0) notes.add('事件成员表里有 $bad 行无法解析，已忽略。');
      return notes.isEmpty ? null : notes.join(' ');
    }

    if (visibleRaw.isEmpty) {
      return MemoryEventSnapshot.empty(
        note: combinedNote(malformed),
        annotationsEnabled: annotationsEnabled,
        annotationsNote: annotationsNote,
      );
    }

    if (eventIds.isNotEmpty) {
      try {
        eventRows = await readMembers(
          withPrimaryColumn: withPrimary,
          byFact: false,
          keys: eventIds,
        );
      } on ProcessException catch (error) {
        if (withPrimary &&
            error.message.contains('no such column') &&
            error.message.contains('is_primary')) {
          eventRows = await readMembers(
            withPrimaryColumn: false,
            byFact: false,
            keys: eventIds,
          );
        } else {
          rethrow;
        }
      }
    }

    final annotations = <String, MemoryEventAnnotation>{};
    var annotationsReadable = false;
    if (annotationsEnabled) {
      try {
        final annotationRows = await _query(
          db.path,
          'select fact_id, annotations from v_event_member_annotations '
          'where fact_id in (${_inClause(ids)})',
        );
        annotationsReadable = true;
        var badAnnotations = 0;
        for (final row in annotationRows) {
          final factId = _text(row['fact_id']);
          final raw = _text(row['annotations']);
          if (!ids.contains(factId) || raw.trim().isEmpty) continue;
          try {
            final decoded = jsonDecode(raw);
            if (decoded is! Map) {
              badAnnotations += 1;
              continue;
            }
            final person = decoded['person'];
            annotations[factId] = MemoryEventAnnotation(
              kind: _text(decoded['kind']),
              hasFocus: decoded['focus'] is List,
              hasPeer:
                  decoded['peer'] is List ||
                  (person is String && person.trim().isNotEmpty),
              change: decoded['change'] == true,
              during: decoded['during'] is List
                  ? (decoded['during'] as List).length
                  : 0,
            );
          } on FormatException {
            badAnnotations += 1;
          }
        }
        if (badAnnotations > 0) {
          annotationsNote = '有 $badAnnotations 条事件标注无法解析，已忽略。';
        }
      } on ProcessException {
        annotationsNote =
            '当前库缺少可选事件标注列或视图（旧库或尚未启用过）；主事件成员仍可显示。';
      } on Object {
        annotationsNote = '暂时读不到可选事件标注；主事件成员仍可显示。';
      }
    }

    int compareMembership(_RawEventMember a, _RawEventMember b) {
      final at = (a.at?.millisecondsSinceEpoch ?? 0).compareTo(
        b.at?.millisecondsSinceEpoch ?? 0,
      );
      if (at != 0) return at;
      final ordinal = a.ordinal.compareTo(b.ordinal);
      if (ordinal != 0) return ordinal;
      return a.eventId.compareTo(b.eventId);
    }

    // 主事件成员：显式 is_primary 优先；缺失/冲突时按时间、顺序、事件编号推导。
    final membersByFact = <String, List<MemoryEventMember>>{};
    final primaryByFact = <String, MemoryEventMember>{};
    for (final entry in visibleRaw.entries) {
      final rows = [...entry.value]..sort(compareMembership);
      _RawEventMember? primaryRow;
      for (final row in rows) {
        if (row.isPrimary) {
          primaryRow = row;
          break;
        }
      }
      if (primaryRow == null) {
        primaryRow = rows.first;
        if (withPrimary) {
          // 坏行/旧数据没有任何主事件标记时，按确定性顺序补选一个。
          final index = rows.indexOf(primaryRow);
          rows[index] = primaryRow.copyWith(isPrimary: true);
          primaryRow = rows[index];
        }
      }
      final primary = MemoryEventMember(
        factId: primaryRow.factId,
        eventId: primaryRow.eventId,
        stage: primaryRow.stage,
        at: primaryRow.at,
        ordinal: primaryRow.ordinal,
        isPrimary: true,
        annotation: annotations[primaryRow.factId],
      );
      primaryByFact[entry.key] = primary;
      final members = <MemoryEventMember>[primary];
      for (final row in rows) {
        if (identical(row, primaryRow) ||
            (row.eventId == primaryRow.eventId &&
                row.factId == primaryRow.factId)) {
          continue;
        }
        members.add(
          MemoryEventMember(
            factId: row.factId,
            eventId: row.eventId,
            stage: row.stage,
            at: row.at,
            ordinal: row.ordinal,
            isPrimary: false,
          ),
        );
      }
      membersByFact[entry.key] = List.unmodifiable(members);
    }

    final byEvent = <String, List<MemoryEventMember>>{};
    final hidden = <String, int>{};
    for (final eventId in eventIds) {
      final sessionId = eventSessions[eventId] ?? '';
      final list = <MemoryEventMember>[];
      final seen = <String>{};
      for (final row in eventRows) {
        if (_text(row['event_id']) != eventId) continue;
        if (_text(row['session_id']) != sessionId) continue;
        final factId = _text(row['fact_id']);
        if (factId.isEmpty) {
          malformed += 1;
          continue;
        }
        if (!ids.contains(factId)) {
          if (seen.add(factId)) hidden[eventId] = (hidden[eventId] ?? 0) + 1;
          continue;
        }
        final primary = primaryByFact[factId];
        final isPrimary = primary != null && primary.eventId == eventId;
        final member = MemoryEventMember(
          factId: factId,
          eventId: eventId,
          stage: _text(row['stage']),
          at: _time(row['at']),
          ordinal: _int(row['ordinal'], 0),
          isPrimary: isPrimary,
          annotation: isPrimary ? annotations[factId] : null,
        );
        if (seen.add(factId)) list.add(member);
      }
      list.sort((a, b) {
        final at = (a.at?.millisecondsSinceEpoch ?? 0).compareTo(
          b.at?.millisecondsSinceEpoch ?? 0,
        );
        if (at != 0) return at;
        final ordinal = a.ordinal.compareTo(b.ordinal);
        if (ordinal != 0) return ordinal;
        return a.factId.compareTo(b.factId);
      });
      byEvent[eventId] = List.unmodifiable(list);
    }
    for (final members in membersByFact.values) {
      for (final member in members) {
        final list = byEvent[member.eventId];
        if (list == null || list.isEmpty) {
          byEvent[member.eventId] = [member];
        } else if (!list.any((item) => item.factId == member.factId)) {
          byEvent[member.eventId] = List.unmodifiable([...list, member]);
        }
      }
    }
    return MemoryEventSnapshot(
      byFact: Map.unmodifiable(primaryByFact),
      byFactMembers: Map.unmodifiable(membersByFact),
      byEvent: Map.unmodifiable(byEvent),
      hiddenByEvent: Map.unmodifiable(hidden),
      note: combinedNote(malformed),
      annotationsEnabled: annotationsEnabled,
      annotationsReadable: annotationsReadable,
      annotationsNote: annotationsNote,
    );
  } on ProcessException catch (error) {
    final message = error.message;
    final missingTable = message.contains('no such table');
    final note = missingTable && message.contains('v_event_members')
        ? '旧版记忆库没有事件成员视图（v_event_members）；需要内核更新后重启创建，未显示阶段链。'
        : missingTable && message.contains('memory_event_member')
        ? '记忆库还没有事件成员表（尚未完成事件整理）；未显示阶段链。'
        : message.contains('no such column')
        ? '事件成员表是旧结构，缺少阶段链所需列；未显示阶段链。'
        : '读不到事件成员：${message.replaceFirst('ProcessException: ', '')}';
    return MemoryEventSnapshot.empty(
      note: note,
      annotationsEnabled: annotationsEnabled,
      annotationsNote: annotationsNote,
    );
  } on Object catch (error) {
    return MemoryEventSnapshot.empty(
      note: '解析事件成员失败：$error',
      annotationsEnabled: annotationsEnabled,
      annotationsNote: annotationsNote,
    );
  }
}

class _RawEventMember {
  const _RawEventMember({
    required this.factId,
    required this.eventId,
    required this.sessionId,
    required this.stage,
    required this.at,
    required this.ordinal,
    required this.isPrimary,
  });

  final String factId;
  final String eventId;
  final String sessionId;
  final String stage;
  final DateTime? at;
  final int ordinal;
  final bool isPrimary;

  _RawEventMember copyWith({bool? isPrimary}) => _RawEventMember(
    factId: factId,
    eventId: eventId,
    sessionId: sessionId,
    stage: stage,
    at: at,
    ordinal: ordinal,
    isPrimary: isPrimary ?? this.isPrimary,
  );
}

bool _eventAnnotationsEnabled() {
  try {
    final raw =
        readPluginConfigField('ondra-memory-graph', 'event-annotations') ??
        readPluginConfigField('ondra-memory-graph', 'eventAnnotations');
    return raw?.trim().toLowerCase() == 'true';
  } on Object {
    return false;
  }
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
