import 'dart:convert' show utf8;
import 'dart:io';

import 'sqlite_cli.dart';

import 'home_dir.dart';

/// 数据维护类操作共用的离线判定与说明（宿主层能力，不属于任一插件）。
const maintenanceOfflineHint =
    '无法确认内核已完全停止，未操作活动数据。请退出内核后使用离线数据目录；当前 stop 接口不等待进程退出。';

/// 当前应用的数据根可能正在启动、重连或关闭，connected=false 并不是离线证明。
/// 在尚无等待式停机/独占租约的接口前，拒绝操作当前根；离线工具可注入已验证的状态。
/// 显式传入的其他目录用于离线迁移与隔离测试，不会调用 chatClient.stop()。
bool maintenanceDataIsOffline(String root) {
  // 不读取默认 HOME：测试和离线工具不得因为安全检查反而触碰真实数据。
  String canonical(String path) =>
      Directory(path).absolute.uri.normalizePath().path;
  return canonical(root) != canonical('$ondraUserHome/.ondra') &&
      !FileSystemEntity.isLinkSync(root);
}

/// 只检查已经复制到暂存目录的数据库，保留其 WAL 一起读取。
/// SQLite 会把空文件视为合法空库，所以还需识别空谷的业务表。
Future<void> verifyExportDatabase(
  Directory staged, {
  required bool mustExist,
}) async {
  final db = File('${staged.path}/user/ondra.db');
  if (!db.existsSync()) {
    if (mustExist || File('${db.path}-wal').existsSync()) {
      throw const FormatException('整包缺少记忆库，未替换已有数据。');
    }
    return;
  }
  final cli = ondraSqliteCli;
  if (cli == null) throw StateError(ondraSqliteMissingHint);
  final check = await Process.run(
    cli,
    [
      '-batch',
      '-bail',
      '-readonly',
      db.path,
      'PRAGMA integrity_check(1); '
          "SELECT 1 FROM sqlite_schema WHERE type = 'table' "
          "AND name IN ('memory_raw','memory_fact','emotion_state','relationship') LIMIT 1;",
    ],
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (check.exitCode != 0 ||
      '${check.stdout}'.replaceAll('\r', '').trim() != 'ok\n1') {
    throw const FormatException('记忆库损坏或不属于空谷，请使用完整备份。');
  }
}
