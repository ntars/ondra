import 'dart:convert';
import 'dart:io';

import '../../../../../app/home_dir.dart';
import '../../../../../app/sqlite_cli.dart';
import '../../ondra-settings/ui/profile_config.dart';
import '../../ondra-settings/ondra-persona/ui/persona_client.dart';
import '../../contracts/relationship_reading_model.dart' show RelationshipReading;

/// 当前关系。没有库、没有表、没有行，一律 `null`。
Future<RelationshipReading?> loadRelationship({
  String? dbPath,
  String? personaId,
}) async {
  final path = dbPath ?? _defaultDbPath();
  if (!File(path).existsSync()) return null;
  final cli = ondraSqliteCli;
  if (cli == null) return null;

  try {
    final rows = await _query(
      cli,
      path,
      // 旧视图没有 persona_id 和 stage_label。用相同查询兼容两个版本，
      // 角色标识只在 Dart 中比较，不拼接到 SQL。
      "select * from v_relationship where peer_id = 'owner' or peer_id like 'owner:%'",
    );
    final row = rows.where((item) {
      final bound = item['persona_id'];
      if (bound != null && bound != '') return bound == personaId;
      return item['peer_id'] == 'owner';
    }).firstOrNull;
    if (row == null) return null;
    final stage = _int(row['stage'], 0);
    if (stage < 1 || stage > 5) return null;
    final label = row['stage_label'];
    return RelationshipReading(
      stage: stage,
      stageLabel: label is String && label.isNotEmpty ? label : '第 $stage 阶段',
      trust: _double(row['trust']),
      familiarity: (row['familiarity'] as num?)?.toDouble(),
      affection: (row['affection'] as num?)?.toDouble(),
      intimacy: (row['intimacy'] as num?)?.toDouble(),
      knownDays: _int(row['known_days'], 0),
      at: _time(row['updated_at']),
    );
  } catch (_) {
    // 表不存在（插件没装）、库被锁、sqlite3 报错——都当「还没有读数」。
    // 右栏是聊天的地方，不该因为一条装饰性读数弹错误。
    return null;
  }
}

String _defaultDbPath() {
  final path = readProfileConfigField('store-sqlite', 'path')?.trim();
  if (path != null && path.isNotEmpty) return path;
  final configured = readProfileConfigField('path-layout', 'root')?.trim();
  final root = configured != null && configured.isNotEmpty
      ? configured
      : Platform.environment['ONDRA_HOME']?.trim();
  if (root == null || root.isEmpty) return '$ondraUserDataRoot/user/ondra.db';
  final expanded = root.startsWith('~/') || root.startsWith('~\\')
      ? '$ondraUserHome/${root.substring(2)}'
      : root;
  return '$expanded/user/ondra.db';
}

Future<List<Map<String, dynamic>>> _query(
  String cli,
  String dbPath,
  String sql,
) async {
  var r = await Process.run(
    cli,
    ['-readonly', '-json', dbPath, sql],
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (r.exitCode != 0) {
    // WAL 库缺 `-wal` / `-shm` 时 `-readonly` 会 CANTOPEN，退回 URI 只读。
    r = await Process.run(
      cli,
      ['-json', 'file:$dbPath?mode=ro', sql],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
  }
  if (r.exitCode != 0) {
    throw ProcessException(cli, const [], 'exit', r.exitCode);
  }
  final text = '${r.stdout}'.trim();
  if (text.isEmpty) return const [];
  final decoded = jsonDecode(text);
  if (decoded is! List) return const [];
  return decoded.whereType<Map<String, dynamic>>().toList(growable: false);
}

int _int(Object? v, int fallback) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('$v') ?? fallback;
}

double _double(Object? v) {
  if (v is num) return v.toDouble();
  return double.tryParse('$v') ?? 0;
}

DateTime? _time(Object? v) {
  final ms = _int(v, 0);
  if (ms <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(ms);
}

/// widget 测试可替换加载器，不在 fake_async 中启动 sqlite 子进程。
Future<RelationshipReading?> loadDefaultRelationship() async {
  if (Platform.environment['FLUTTER_TEST'] == 'true' ||
      personaClient.packs.isEmpty ||
      personaClient.pendingPackChange) {
    return null;
  }
  return loadRelationship(personaId: personaClient.active.id);
}
