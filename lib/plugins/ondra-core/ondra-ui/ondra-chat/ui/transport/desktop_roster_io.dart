import 'dart:convert';
import 'dart:io';

import '../../../../../../app/sqlite_cli.dart';
import 'desktop_records_io.dart';

/// Store only per-role receipt counters and opt-outs. The conversation JSONL
/// and the kernel outbox remain the authoritative sources for messages.
class DesktopRoster {
  DesktopRoster(this.directory, this.database);
  final Directory directory;
  final String database;
  final unread = <String, int>{};
  final muted = <String>{};
  final visited = <String>{};
  final checked = <String, DateTime>{};
  bool hasSelected = false;

  File get _file => File('${directory.path}/roles.json');

  static Map _records(Directory directory) {
    final file = File('${directory.path}/roles.json');
    if (FileSystemEntity.isLinkSync(file.path)) {
      throw const FileSystemException('角色收件记录不能是符号链接。');
    }
    return file.existsSync() ? jsonDecode(file.readAsStringSync()) as Map : {};
  }

  static bool followsLoader(Directory directory) =>
      _records(directory)['followsLoader'] == true;

  void load(Iterable<String> installed) {
    unread.clear();
    muted.clear();
    visited.clear();
    checked.clear();
    final records = _records(directory);
    hasSelected = records['followsLoader'] == true;
    for (final id in installed) {
      if (!RegExp(r'^[a-z][a-z0-9_-]{1,63}$').hasMatch(id)) continue;
      final data = records[id];
      if (data is Map) {
        if (data['unread'] case final int count when count > 0) {
          unread[id] = count;
        }
        if (data['muted'] == true) muted.add(id);
        if (data['checked'] case final int time) {
          checked[id] = DateTime.fromMillisecondsSinceEpoch(time);
        }
      }
      final folder = '${directory.path}/role-$id';
      if (!FileSystemEntity.isLinkSync(folder) &&
          File('$folder/current.txt').existsSync()) {
        visited.add(id);
      }
    }
  }

  void save() {
    writeDesktopRecord(
      _file,
      jsonEncode({
        'followsLoader': hasSelected,
        for (final id in {...visited, ...unread.keys, ...muted})
          id: {
            'unread': unread[id] ?? 0,
            'muted': muted.contains(id),
            'checked': checked[id]?.millisecondsSinceEpoch,
          },
      }),
    );
  }

  /// SQLite is read only for a scheduling hint. Only the original kernel
  /// checks the evidence, clock, quiet hours and delivery policy at send time.
  Future<Set<String>> deadlines(DateTime now) async {
    final cli = ondraSqliteCli;
    if (cli == null || !File(database).existsSync()) return {};
    final stamp = now.millisecondsSinceEpoch;
    final horizon = stamp + const Duration(minutes: 2).inMilliseconds;
    final query =
        """select owner_key from v_promise_deadlines
      where due_at<=$horizon and expires_at>$stamp
      group by owner_key order by min(due_at)""";
    try {
      final result = await Process.run(cli, [
        '-readonly',
        '-noheader',
        database,
        query,
      ], stdoutEncoding: utf8);
      if (result.exitCode == 0) {
        return const LineSplitter().convert(result.stdout as String).toSet();
      }
    } on ProcessException {
      // Degraded hosts still poll visited roles on the normal cadence.
    }
    return {};
  }

  String? nextWake(
    DateTime now,
    Set<String> hot,
    Set<String> due, {
    required Set<String> enabled,
  }) {
    final eligible = visited.where(
      (id) => enabled.contains(id) && !hot.contains(id) && !muted.contains(id),
    );
    Duration age(String id) {
      final at = checked[id];
      return at == null || now.isBefore(at)
          ? const Duration(days: 1)
          : now.difference(at);
    }

    final ready = eligible
        .where(
          (id) =>
              age(id) >=
              (due.contains(id)
                  ? const Duration(seconds: 30)
                  : const Duration(minutes: 15)),
        )
        .toList();
    final order = due.toList();
    ready.sort((a, b) {
      if (due.contains(a) != due.contains(b)) return due.contains(a) ? -1 : 1;
      if (due.contains(a)) {
        return order.indexOf(a).compareTo(order.indexOf(b));
      }
      final byAge = age(b).compareTo(age(a));
      return byAge == 0 ? a.compareTo(b) : byAge;
    });
    return ready.firstOrNull;
  }
}
