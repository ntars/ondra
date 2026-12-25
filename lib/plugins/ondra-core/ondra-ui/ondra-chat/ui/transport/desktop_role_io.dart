import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../../ondra-settings/ui/profile_config.dart';
import 'desktop_records_io.dart';

/// A running kernel never follows the settings page's mutable selection.
/// Only its owner may reuse pre-upgrade, single-persona state.
class DesktopRole {
  DesktopRole._(
    this.id,
    this.root,
    this.original,
    this.database,
    this.packs,
    this.dailySettings,
  );

  final String id;
  final String root;
  final bool original;
  final String database;
  final String packs;
  final String dailySettings;

  static DesktopRole bind({
    required String personaId,
    required String dataRoot,
    required String dshHome,
    required Directory sessions,
    required String initialId,
  }) {
    final valid = RegExp(r'^[a-z][a-z0-9_-]{1,63}$');
    if (!valid.hasMatch(personaId) || !valid.hasMatch(initialId)) {
      throw const FormatException('角色标识无效，未建立会话。');
    }
    String? field(String section, String key) {
      final s = readPluginConfigField(
        'ondra-$section',
        key,
        dshHome: dshHome,
      )?.trim();
      return s == null || s.isEmpty ? null : s;
    }

    final shared = Directory(dataRoot).absolute;
    final user = Directory('${shared.path}/user');
    final owner = File('${sessions.path}/original.txt');
    final roles = Directory('${user.path}/desktop-roles');
    final private = Directory('${roles.path}/role-$personaId');
    for (final entity in [user, roles, private, owner]) {
      if (FileSystemEntity.isLinkSync(entity.path)) {
        throw const FileSystemException('角色目录或归属记录不能是符号链接。');
      }
    }
    final original = withDesktopLock(sessions, () {
      if (owner.existsSync()) return owner.readAsStringSync().trim();
      // Only the startup role can claim the pre-upgrade files. Changing the
      // foreground, removing a pack or reconnecting must never reassign them.
      if (roles.existsSync()) {
        throw StateError('原有资料的角色归属无法确认，已停止加载。');
      }
      writeDesktopRecord(owner, initialId);
      return initialId;
    });
    if (!valid.hasMatch(original)) throw StateError('原有资料的角色归属记录损坏。');
    final primary = personaId == original;
    final root = primary ? shared : private;
    final dir =
        field('persona-loader', 'user-subdir') ??
        field('persona-loader', 'userSubdir') ??
        'personas';
    if (dir == '.' || dir == '..' || dir.contains(RegExp(r'[/\\:]'))) {
      throw const FormatException('人设包目录无效。');
    }
    final database = field('store-sqlite', 'path') ?? '${user.path}/ondra.db';
    if (!File(database).isAbsolute) throw StateError('多角色的记忆库需要绝对路径。');
    final packs = '${user.path}/$dir';
    final dailySettings = '${user.path}/daily-life-settings.json';
    for (final path in [
      packs,
      dailySettings,
      '${root.path}/user',
      '${root.path}/user/emotion.db',
      '${root.path}/storage',
      '${root.path}/workspace',
      database,
    ]) {
      if (FileSystemEntity.isLinkSync(path)) {
        throw const FileSystemException('角色数据路径不能是符号链接。');
      }
    }
    if (!primary) {
      final local = Directory('${root.path}/user')..createSync(recursive: true);
      // Older daily schedules are already partitioned by a digest of the
      // exact kernel ID. Copy only this one record, never the shared defaults.
      final hash = sha256
          .convert(utf8.encode(personaId))
          .toString()
          .substring(0, 24);
      final filename = 'daily-life-$hash.json';
      final old = File('${user.path}/$filename');
      final target = File('${local.path}/$filename');
      if (FileSystemEntity.isLinkSync(target.path)) {
        throw const FileSystemException('每日生活记录不能是符号链接。');
      }
      if (!target.existsSync() &&
          FileSystemEntity.typeSync(old.path, followLinks: false) ==
              FileSystemEntityType.file) {
        withDesktopLock(sessions, () {
          if (!target.existsSync()) {
            writeDesktopRecord(target, old.readAsStringSync());
          }
        });
      }
    }
    return DesktopRole._(
      personaId,
      root.path,
      primary,
      database,
      packs,
      dailySettings,
    );
  }

  /// Applied after the user's profile. Keep the existing, owner-aware SQLite
  /// repository (including explicitly public facts) and global pack catalog.
  /// File-backed queues, diaries, proactive state and DSH jobs stay private.
  String get overlay {
    return jsonEncode([
      if (!original) ...[
        {
          'id': 'storage-json',
          'name': '@deepseek-ai/dsh-storage-json',
          'config': {'root': '$root/storage'},
        },
        // One account may only have one desktop listener.
        for (final name in [
          'bot-qq',
          'bot-wecom',
          'bot-feishu',
          'bot-dingtalk',
          'bot-wechat-claw',
          'desktop-mcp',
        ])
          {
            'id': name,
            'name': '@ondra/cordis-plugin-ondra-$name',
            'disabled': true,
          },
      ],
    ]);
  }

  Map<String, String> environment(File acknowledgement) => {
    'ONDRA_DESKTOP_ROLE': id,
    'ONDRA_DESKTOP_ROLE_READY': acknowledgement.absolute.path,
    'ONDRA_DESKTOP_DATABASE': database,
    'ONDRA_DESKTOP_PACKS': packs,
    'ONDRA_DESKTOP_DAILY_SETTINGS': dailySettings,
    'ONDRA_HOME': root,
    'ONDRA_DESKTOP_PRIVATE_STATE': original ? '0' : '1',
  };

  void verify(File ack, int processId) {
    final data = ack.existsSync() ? jsonDecode(ack.readAsStringSync()) : null;
    if (data is! Map ||
        data['pid'] != processId ||
        data['persona'] != id ||
        data['loader'] != id ||
        data['available'] != true ||
        data['root'] is! String ||
        Directory(data['root'] as String).absolute.uri !=
            Directory(root).absolute.uri ||
        data['database'] is! String ||
        File(data['database'] as String).absolute.uri !=
            File(database).absolute.uri ||
        (!original && data['privateState'] != true)) {
      throw StateError('内核没有确认角色 $id 的人设和数据目录，已拒绝接入。');
    }
  }
}
