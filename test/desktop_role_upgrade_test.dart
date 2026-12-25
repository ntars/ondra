import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/app/sqlite_cli.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-backup/ui/backup_engine_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/desktop_roster_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/desktop_session_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/stdio_transport_io.dart';

void main() {
  test('升级按内核固定角色认领旧资料，后续切换只复用本人的日程和会话', () async {
    final home = await Directory.systemTemp.createTemp('role-upgrade-');
    addTearDown(() => home.delete(recursive: true));
    final root = '${home.path}/.ondra';
    final profile = File('$root/dsh/profiles/ondra/cordis.patch.yml');
    profile.parent.createSync(recursive: true);
    profile.writeAsStringSync('''
- insert:
    - id: ondra-persona-loader
      name: '@ondra/cordis-plugin-ondra-persona-loader'
      config:
        active-persona: role-b
    - id: ondra-persona-core
      name: '@ondra/cordis-plugin-ondra-persona-core'
      config:
        persona-id: role-a
''');
    Directory('$root/dsh/sessions').createSync(recursive: true);
    File('$root/dsh/desktop-session').writeAsStringSync('ondra-1-2');
    final old = File('$root/chat/history.jsonl');
    old.parent.createSync(recursive: true);
    old.writeAsStringSync('{"role":"user","text":"旧约定","at":1}\n');
    String name(String id) =>
        'daily-life-${sha256.convert(utf8.encode(id)).toString().substring(0, 24)}.json';
    Directory('$root/user').createSync(recursive: true);
    for (final id in ['role-a', 'role-b']) {
      File('$root/user/${name(id)}').writeAsStringSync(jsonEncode({'id': id}));
    }
    StdioDshTransport create() {
      final client = StdioDshTransport(
        desktopProactive: true,
        environment: {'HOME': home.path, 'USERPROFILE': home.path},
      );
      addTearDown(client.dispose);
      return client;
    }

    final transport = create();
    expect(transport.previousDesktopPersona(), 'role-a');
    final b = transport.bindRole('role-b', initialId: 'role-b');
    expect((await b.load()).records, isEmpty);
    expect(transport.role!.original, isFalse);
    final folder = transport.role!.root;
    final schedule = File('$folder/user/${name('role-b')}');
    expect(jsonDecode(schedule.readAsStringSync())['id'], 'role-b');
    expect(File('$folder/user/${name('role-a')}').existsSync(), isFalse);
    schedule.writeAsStringSync('{"updated":true}');
    final other = create();
    expect(other.previousDesktopPersona(), 'role-a');
    final a = other.bindRole('role-a', initialId: 'role-b');
    expect((await a.load()).records.single.text, '旧约定');
    expect(other.ownedSessions(), {'ondra-1-2'});
    expect(other.role!.original, isTrue);
    final dir = other.roleDirectory.parent;
    DesktopRoster(dir, other.role!.database)
      ..hasSelected = true
      ..save();
    final restarted = create();
    expect(restarted.previousDesktopPersona(), isNull);
    restarted.bindRole('role-b', initialId: 'role-b');
    expect(jsonDecode(schedule.readAsStringSync())['updated'], isTrue);
    expect(restarted.role!.original, isFalse);
    expect(File('${dir.path}/original.txt').readAsStringSync(), 'role-a');
    expect(old.existsSync(), isTrue);
  });

  test('多角色快照导入空目录后先打开次角色，旧归属、历史、情绪和未读仍各自独立', () async {
    final folder = await Directory.systemTemp.createTemp('desktop-backup-');
    addTearDown(() => folder.delete(recursive: true));
    final source = '${folder.path}/source';
    final target = '${folder.path}/clean';
    final output = '${folder.path}/snapshot';
    const sessions = {'role-a': 'ondra-300-1', 'role-b': 'ondra-300-2'};
    StdioDshTransport transport(String home) {
      final t = StdioDshTransport(
        desktopProactive: true,
        environment: {'HOME': home, 'USERPROFILE': home},
      );
      addTearDown(t.dispose);
      return t;
    }

    Future<String> emotion(String root, String statement) async {
      final file = File('$root/user/emotion.db');
      await file.parent.create(recursive: true);
      final result = await Process.run(ondraSqliteCli!, [file.path, statement]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return result.stdout.toString().trim();
    }

    for (final entry in sessions.entries) {
      final t = transport(source);
      final history = t.bindRole(entry.key, initialId: 'role-a');
      final root = '$source/.ondra';
      final session = DesktopSession.forPersona(
        home: '$root/dsh',
        workspace: '${t.role!.root}/workspace',
        personaId: entry.key,
        dataRoot: root,
      );
      session.select(entry.value);
      await history.append([
        ChatHistoryRecord(role: 'user', text: '仅给${entry.key}', at: 1),
      ]);
      if (!t.role!.original) {
        await emotion(
          t.role!.root,
          "create table state(name);insert into state values('role-b')",
        );
        DesktopRoster(t.roleDirectory.parent, t.role!.database)
          ..visited.addAll(sessions.keys)
          ..muted.add('role-a')
          ..unread['role-b'] = 3
          ..hasSelected = true
          ..save();
      }
    }
    final engine = BackupEngine(home: '$source/.ondra');
    final snapshot = await engine.create();
    expect(snapshot.ok, isTrue, reason: snapshot.message);
    final exported = await engine.exportTo(snapshot.snapshotId!, output);
    expect(exported.ok, isTrue, reason: exported.message);
    final clean = BackupEngine(
      home: '$target/.ondra',
      dataIsOffline: () => true,
    );
    final imported = await clean.importFrom(output);
    expect(imported.ok, isTrue, reason: imported.message);
    final restored = await clean.restore(imported.snapshotId!);
    expect(restored.ok, isTrue, reason: restored.message);
    for (final id in ['role-b', 'role-a']) {
      final t = transport(target);
      final history = t.bindRole(id, initialId: 'role-b');
      expect(t.role!.original, id == 'role-a');
      expect(t.ownedSessions(), {sessions[id]!});
      expect((await history.load()).records.single.text, '仅给$id');
      if (id == 'role-b') {
        expect(await emotion(t.role!.root, 'select name from state'), 'role-b');
        final roster = DesktopRoster(t.roleDirectory.parent, t.role!.database)
          ..load(sessions.keys);
        expect(roster.visited, sessions.keys.toSet());
        expect(roster.muted, {'role-a'});
        expect(roster.unread, {'role-b': 3});
        expect(roster.hasSelected, isTrue);
      }
    }
  }, skip: ondraSqliteCli == null ? '需要 SQLite 读取恢复后的情绪库' : false);

  test('角色目录联接到另一份资料时，连接和备份都拒绝跟随', () async {
    final home = await Directory.systemTemp.createTemp('desktop-junction-');
    addTearDown(() => home.delete(recursive: true));
    final root = '${home.path}/.ondra';
    final original = Directory('${home.path}/separate/.ondra/user')
      ..createSync(recursive: true);
    final marker = File('${original.path}/diary.json')
      ..writeAsStringSync('private');
    final t = StdioDshTransport(
      desktopProactive: true,
      environment: {'HOME': home.path, 'USERPROFILE': home.path},
    );
    addTearDown(t.dispose);
    final roles = Directory('$root/user/desktop-roles')
      ..createSync(recursive: true);
    File('$root/prefs.json').writeAsStringSync('{}');
    final link = Link('${roles.path}/role-second');
    if (Platform.isWindows) {
      final result = await Process.run(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          r'New-Item -ItemType Junction -Path $env:TEST_LINK -Target $env:TEST_TARGET -ErrorAction Stop',
        ],
        environment: {'TEST_LINK': link.path, 'TEST_TARGET': original.path},
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
    } else {
      await link.create(original.path);
    }
    addTearDown(() => link.delete());
    expect(
      () => t.bindRole('second', initialId: 'first'),
      throwsA(isA<FileSystemException>()),
    );
    final result = await BackupEngine(home: root).create();
    expect(result.ok, isFalse, reason: result.message);
    expect(marker.readAsStringSync(), 'private');
  });
}
