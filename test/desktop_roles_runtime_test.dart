@Timeout(Duration(minutes: 6))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/app/notifier.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/stdio_transport_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/desktop_model_pool_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/desktop_roster_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/desktop_sessions_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/role_inbox.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-history/ui/history_sessions.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/persona_client.dart';

import 'support/desktop_role_fixture.dart';
import 'support/role_bundle.dart';

const _promises = {
  'oh-jingjing': '面试材料',
  'spring-rain': '花束照片',
  'tea': '读书笔记',
  'kite': '旅行地图',
};

const _bookSpirit = '你是藏书阁的书灵，没有身体。主动联络时只能在书页上写字。';

void main() {
  final runtime = Platform.environment['ONDRA_TEST_RUNTIME'];
  for (final (mode, title) in [
    ('empty', '两个真实桌面内核交错回答、分别恢复，错误角色无法进入会话'),
    ('import', '导入、忙时拒绝覆盖、空闲热更新和重装都按同一角色恢复聊天'),
    ('deadline', '暂停角色不发，后台唤醒只给本人投递一次承诺提醒'),
    ('deadline-five', '五人同时使用，四个后台角色同一分钟到期，各自只提醒一次'),
    ('rotation', '旧资料中只启用十个角色，逐一对话、断线和唤醒均不启用超额角色'),
  ]) {
    test(title, () async {
      Notifier.probe = NotifierProbe();
      addTearDown(() => Notifier.probe = null);
      final home = await Directory.systemTemp.createTemp('ondra-roles-');
      final model = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final endpoint = 'http://127.0.0.1:${model.port}';
      final exe = '$runtime/${Platform.isWindows ? "node.exe" : "node"}';
      final asked = Completer<void>();
      final release = Completer<void>();
      final prompts = <String>[];
      final savedClient = chatClient;
      DesktopChats? runtimeChats;
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        foregroundChat.value = savedClient;
        await runtimeChats?.shutdown();
        await model.close(force: true);
        await home.delete(recursive: true);
      });
      model.listen((request) async {
        final out = request.response;
        if (!request.uri.path.endsWith('/chat/completions')) {
          out.write('{"data":[]}');
          await out.close();
          return;
        }
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        final prompt = jsonEncode(body['messages']);
        prompts.add(prompt);
        if (mode == 'deadline-five') {
          final item = _promises.values.where(prompt.contains).single;
          final reminder = prompt.contains('提醒时说清惦记的具体事项');
          await answerRole(out, reminder ? '$item准备好了吗？' : '好，等你发。');
          return;
        }
        if (prompt.contains('石榴暗号') && !asked.isCompleted) {
          asked.complete();
          await release.future;
        }
        final reply = mode == 'deadline'
            ? (prompts.length == 1 ? '好，等你发。' : '对了，面试材料现在方便发吗？')
            : mode == 'rotation'
            ? '收到第${prompts.length}封信。'
            : prompt.contains('石榴暗号')
            ? '我记住石榴了。'
            : '我记住春雨了。';
        await answerRole(out, reply);
      });
      final setup = await Process.run(exe, [
        File('test/support/desktop_proactive_profile.mjs').absolute.path,
        home.path,
        '$endpoint/v1',
        mode.startsWith('deadline') ? mode : 'empty',
      ]);
      expect(setup.exitCode, 0, reason: setup.stderr.toString());
      const a = 'oh-jingjing', b = 'spring-rain';
      final root = '${home.path}/.ondra';
      final packs = Directory('$root/user/personas')
        ..createSync(recursive: true);
      final names = {
        a: '哦鲸鲸',
        if (mode != 'import') b: '春雨',
        if (mode == 'deadline-five') ...{
          'tea': '林澈',
          'kite': '江遥',
          'island': '小满',
        },
        if (mode == 'rotation')
          for (var n = 2; n < 20; n++) 'friend-$n': '来客$n',
      };
      for (final entry in names.entries.skip(1)) {
        final id = entry.key, name = entry.value;
        final spirit = mode == 'deadline-five' && id == 'tea';
        final archive = Archive()
          ..addFile(
            ArchiveFile.string(
              'meta.json',
              jsonEncode({
                'slug': id, 'name': name,
                if (spirit) 'files': {'references/voice.md': '角色笔记'},
              }),
            ),
          )
          ..addFile(
            ArchiveFile.string(
              'SKILL.md',
              spirit
                  ? '# $name\n\n$_bookSpirit\n\n## 按需读取\n[角色笔记](references/voice.md)'
                  : '# $name\n\n你是$name，在山茶花店工作。你的工号是【$id】。',
            ),
          );
        if (spirit) {
          archive.addFile(ArchiveFile.string('references/voice.md',
              '## 聊天表达\n落款只用一枚松印。\n## 动作与演绎\n旧版开场先挥动翅膀。\n## 场景示例\n「我飞回来啦。」'));
        }
        File('${packs.path}/$id.skill.zip')
            .writeAsBytesSync(ZipEncoder().encode(archive));
      }
      final transports = <String, StdioDshTransport>{};
      StdioDshTransport create(DesktopModelPool pool, String id) {
        return transports[id] = roleTransport(
          pool: pool,
          runtime: runtime!,
          home: home,
          endpoint: endpoint,
          mode: mode,
        );
      }

      var allowWrites = true;
      String saved = a;
      final personas = PersonaClient(
        home: root,
        bundle: RoleBundle({
          ...names,
          if (mode == 'empty') 'missing-role': '未安装',
        }),
        configReader: (section, key) => key == 'active-persona' ? saved : null,
        configWriter: (section, key, value) {
          if (!allowWrites) return false;
          saved = value.toString();
          return true;
        },
      );
      final inbox = RoleInbox();
      await personas.load();
      if (mode == 'rotation') {
        expect(personas.installed, hasLength(20));
        expect(personas.packs, hasLength(10));
        final extra = Directory('$root/sessions/desktop/role-friend-10')
          ..createSync(recursive: true);
        File('${extra.path}/current.txt').writeAsStringSync('ondra-500-10');
        File('${extra.parent.path}/roles.json')
            .writeAsStringSync('{"friend-10":{"unread":3}}');
      }
      var time = mode.startsWith('deadline')
          ? DateTime.parse('2026-12-08T05:00:00Z')
          : DateTime.now();
      final sessions = runtimeChats = DesktopChats(
        personas,
        create,
        now: () => time,
        inbox: inbox,
      );
      await sessions.prepare(reload: false);
      final first = chatClient;
      await first.connect();
      String log() =>
          File('$root/logs/transport.log')
              .readAsStringSync()
              .split('\n')
              .reversed
              .take(25)
              .join('\n');
      expect(first.offlineReason, isNull, reason: log());
      if (mode == 'import') {
        final source = Directory('${home.path}/角色包')..createSync();
        File('${source.path}/meta.json')
            .writeAsStringSync(jsonEncode({'slug': b, 'name': '春雨'}));
        final skill = File('${source.path}/SKILL.md')
          ..writeAsStringSync('# 春雨\n\n你是春雨，在山茶花店工作。');
        final selected = await personas.importPack(archivePath: source.path);
        expect(selected.ok, isTrue, reason: '${selected.message} ${log()}');
        expect(selected.message, isNot(contains('重启')));
        expect(personas.active.id, b);
        final second = chatClient;
        final originalSession = transports[b]!.sessionId;
        final pending = second.send('石榴暗号');
        await asked.future.timeout(const Duration(seconds: 16));
        expect(prompts.single, contains('山茶花店'));
        skill.writeAsStringSync('# 春雨\n\n你是春雨，在月光书屋工作。');
        final busy = await personas.importPack(archivePath: source.path);
        expect(busy.ok, isFalse);
        expect(busy.message, contains('处理任务'));
        expect(
          File('$root/personas/$b/SKILL.md').readAsStringSync(),
          contains('山茶花店'),
        );
        release.complete();
        expect(await pending, SendOutcome.sent);
        second.composerDraft = '留给春雨的草稿';
        final update = await personas.importPack(archivePath: source.path);
        expect(update.ok, isTrue, reason: '${update.message} ${log()}');
        expect(chatClient, same(second));
        expect(chatClient.composerDraft, '留给春雨的草稿');
        expect(transports[b]!.sessionId, originalSession);
        expect(first.connected, isTrue);
        expect(await second.send('你在哪里上班？'), SendOutcome.sent);
        expect(prompts.last, contains('月光书屋'));
        expect(prompts.last, isNot(contains('山茶花店')));
        expect(prompts.last, contains('石榴暗号'));
        final removed = await personas.remove(b);
        expect(removed.ok, isTrue, reason: removed.message);
        expect(removed.message, isNot(contains('重启')));
        expect(chatClient, same(first));
        expect(chatClient.messages, isEmpty);
        expect(personas.packs, hasLength(1));
        expect(transports[b]!.isConnected, isFalse);
        expect(File('${packs.path}/$b.skill.zip').existsSync(), isFalse);
        final restored = await personas.importPack(archivePath: source.path);
        expect(restored.ok, isTrue, reason: '${restored.message} ${log()}');
        expect(transports[b]!.sessionId, originalSession);
        expect(chatClient.messages.first.text, '石榴暗号');
        expect(chatClient.messages, hasLength(4));
        return;
      }
      if (mode == 'deadline-five') {
        final clients = <String, ChatClient>{};
        for (final entry in _promises.entries) {
          if (entry.key != a) {
            final changed = await personas.switchTo(entry.key);
            expect(changed.ok, isTrue, reason: changed.message);
          }
          clients[entry.key] = chatClient;
          final msg = '我答应你今天13:01把${entry.value}发给你';
          expect(await chatClient.send(msg), SendOutcome.sent, reason: log());
          time = time.add(const Duration(seconds: 1));
        }
        expect((await personas.switchTo('island')).ok, isTrue);
        final front = chatClient;
        final roster = DesktopRoster(
          Directory('$root/sessions/desktop'),
          '$root/user/ondra.db',
        );
        expect(await roster.deadlines(time), unorderedEquals(_promises.keys));
        expect(prompts, hasLength(4));
        expect(inbox.total, 0);
        expect(transports.values.where((t) => t.isConnected), hasLength(3));
        for (final id in _promises.keys) {
          final dir = transports[id]!.role!.root;
          File('$dir/fixture-minutes').writeAsStringSync('1');
        }
        time = time.add(const Duration(minutes: 1));
        // Compress polling only. Four real kernels must verify, generate,
        // commit and deliver through just two background slots.
        final watch = Stopwatch()..start();
        while (inbox.total < 4 && watch.elapsed.inSeconds < 35) {
          await sessions.checkBackground();
          expect(chatClient, same(front));
          expect(front.messages, isEmpty);
          expect(
            transports.values.where((t) => t.isConnected).length,
            lessThanOrEqualTo(3),
          );
          await Future<void>.delayed(const Duration(milliseconds: 400));
          time = time.add(const Duration(seconds: 20));
        }
        expect(inbox.total, 4, reason: log());
        expect(await roster.deadlines(time), isEmpty);
        for (final entry in clients.entries) {
          expect(inbox[entry.key].unread, 1);
          final item = _promises[entry.key]!;
          final reminder = prompts.singleWhere(
            (p) => p.contains(item) && p.contains('【主动联系】'),
          );
          expect(reminder.contains(_bookSpirit), entry.key == 'tea');
          expect(reminder.contains('落款只用一枚松印'), entry.key == 'tea');
          expect(reminder, isNot(contains('挥动翅膀')));
          expect(reminder, isNot(contains('我飞回来啦')));
          expect(reminder, isNot(contains('【island】')));
          if (entry.key != a && entry.key != 'tea') {
            expect(reminder, contains('【${entry.key}】'));
          }
          expect(entry.value.messages.map((m) => m.text), [
            '我答应你今天13:01把$item发给你',
            '好，等你发。',
            '$item准备好了吗？',
          ]);
          await entry.value.lastPersist;
        }
        await sessions.pause();
        await sessions.closeTransports();
        await sessions.prepare(reload: true);
        await chatClient.connect();
        expect(personas.active.id, 'island');
        expect(inbox.total, 4);
        for (final entry in _promises.entries) {
          expect((await personas.switchTo(entry.key)).ok, isTrue);
          expect(chatClient.messages, hasLength(3));
          expect(chatClient.messages.last.text, '${entry.value}准备好了吗？');
          expect(inbox[entry.key].unread, 0);
        }
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(inbox.total, 0);
        expect(prompts, hasLength(8));
        return;
      }
      if (mode == 'deadline') {
        const promise = '我答应你今天13:01把面试材料发给你';
        expect(await first.send(promise), SendOutcome.sent);
        await inbox.pauseBackground!(a, true);
        final changed = await personas.switchTo(b);
        expect(changed.ok, isTrue, reason: changed.message);
        final second = chatClient;
        await sessions.checkBackground();
        expect(first.connected, isFalse);
        time = time.add(const Duration(minutes: 1));
        File('$root/fixture-minutes').writeAsStringSync('1');
        await sessions.checkBackground();
        expect(inbox[a].online, isFalse);
        expect(prompts, hasLength(1));
        await inbox.pauseBackground!(a, false);
        await sessions.checkBackground();
        expect(inbox[a].online, isTrue, reason: log());
        final watch = Stopwatch()..start();
        while (inbox[a].unread == 0 && watch.elapsed.inSeconds < 15) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(prompts, hasLength(2), reason: log());
        expect(prompts.last, contains('提醒时说清惦记的具体事项'));
        expect(prompts.last, isNot(contains('山茶花店')));
        expect(first.messages.last.text, '对了，面试材料现在方便发吗？', reason: log());
        expect(chatClient, same(second));
        expect(second.messages, isEmpty);
        expect(inbox[a].unread, 1);
        await first.lastPersist;
        await Future<void>.delayed(const Duration(seconds: 1));
        await sessions.pause();
        await sessions.closeTransports();
        await sessions.prepare(reload: true);
        await chatClient.connect();
        expect(personas.active.id, b);
        expect(inbox[a].unread, 1);
        expect((await personas.switchTo(a)).ok, isTrue);
        await Future<void>.delayed(const Duration(seconds: 3));
        expect(inbox.total, 0);
        expect(prompts, hasLength(2));
        expect(chatClient.messages, hasLength(3));
        return;
      }
      if (mode == 'rotation') {
        expect((await personas.switchTo('friend-10')).ok, isFalse);
        expect(inbox.total, 0);
        await sessions.checkBackground();
        expect(transports.containsKey('friend-10'), isFalse);
        final owners = <String>{};
        int online() => transports.values.where((t) => t.isConnected).length;
        var index = 0;
        final elapsed = Stopwatch()..start();
        for (final id in names.keys.take(10)) {
          if (id != a) {
            final r = await personas.switchTo(id);
            expect(r.ok, isTrue, reason: '${r.message} ${log()}');
          }
          expect(online(), lessThanOrEqualTo(3));
          expect(transports[id]!.role!.id, id);
          expect(owners.add(transports[id]!.sessionId!), isTrue);
          expect(chatClient.messages, isEmpty);
          expect(
            await chatClient.send('密语〔$index〕'),
            SendOutcome.sent,
            reason: log(),
          );
          final prompt = prompts.last;
          if (id != a) expect(prompt, contains('【$id】'));
          expect(prompt, contains('密语〔$index〕'));
          for (var i = 0; i < index; i++) {
            expect(prompt, isNot(contains('密语〔$i〕')));
          }
          index++;
          time = time.add(const Duration(seconds: 5));
        }
        expect(owners, hasLength(10));
        expect(online(), 3);
        expect((await personas.switchTo(b)).ok, isTrue);
        expect(chatClient.messages.first.text, '密语〔1〕');
        final session = transports[b]!.sessionId;
        transports[b]!.dispose();
        expect(chatClient.connected, isFalse);
        time = time.add(const Duration(seconds: 30));
        await sessions.checkBackground();
        expect(chatClient.connected, isTrue, reason: log());
        expect(transports[b]!.sessionId, session);
        expect(prompts, hasLength(10));
        time = time.add(const Duration(minutes: 17));
        await sessions.checkBackground();
        expect(online(), 2);
        expect(inbox[a].online, isTrue);
        expect(chatClient.messages.first.text, '密语〔1〕');
        expect(personas.active.id, b);
        expect(inbox.total, 0);
        expect(transports, hasLength(10));
        final ledger = File('$root/sessions/desktop/roles.json');
        expect(jsonDecode(ledger.readAsStringSync())['friend-10']['unread'], 3);
        printOnFailure(log());
        // ignore: avoid_print
        print(
          '10 of 20 restored roles, 3 warm kernels, reconnect + wake: ${elapsed.elapsed}',
        );
        return;
      }
      final pending = first.send('石榴暗号');
      await asked.future.timeout(
        const Duration(seconds: 16),
        onTimeout: () => fail(log()),
      );
      first.composerDraft = '留给鲸鲸的草稿';
      first.attach(const ChatAttachment(path: 'foo.png', name: 'foo.png'));
      await expectLater(sessions.pause(), throwsStateError);
      final changing = personas.switchTo(b);
      expect((await personas.switchTo(a)).ok, isFalse);
      final changed = await changing;
      expect(changed.ok, isTrue, reason: '${changed.message} ${log()}');
      expect(changed.pendingRestart, isFalse);
      expect(personas.generation, 1);
      expect(saved, b);
      final second = chatClient;
      expect(second.composerDraft, isEmpty);
      expect(second.attachments, isEmpty);
      expect(second.offlineReason, isNull, reason: log());
      expect(await second.send('春雨暗号'), SendOutcome.sent, reason: log());
      expect(first.busy, isTrue);
      release.complete();
      expect(await pending, SendOutcome.sent);
      final other = prompts.firstWhere((prompt) => prompt.contains('春雨暗号'));
      expect(other, contains('山茶花店'));
      expect(other, isNot(contains('石榴暗号')));
      expect(prompts.first, isNot(contains('山茶花店')));
      expect(second.messages.last.text, contains('春雨'));
      expect(first.messages.last.text, contains('石榴'));
      final bHistory = await readSessions(dshHome: '$root/dsh');
      expect(bHistory.map((s) => s.title), ['春雨暗号']);
      expect(inbox[a].unread, 1);
      expect(inbox[b].unread, 0);
      allowWrites = false;
      expect((await personas.switchTo(a)).ok, isFalse);
      expect(chatClient, same(second));
      expect(personas.active.id, b);
      expect(inbox[a].unread, 1);
      expect(personas.generation, 1);
      allowWrites = true;
      expect((await personas.switchTo(a)).ok, isTrue);
      expect(chatClient, same(first));
      expect(first.composerDraft, '留给鲸鲸的草稿');
      expect(first.attachments.single.name, 'foo.png');
      final aHistory = await readSessions(dshHome: '$root/dsh');
      expect(aHistory.map((s) => s.title), ['石榴暗号']);
      expect(
        await readSessionMessages(
          bHistory.single.id,
          dshHome: '$root/dsh',
          sourcePath: bHistory.single.sourcePath,
        ),
        isEmpty,
      );
      expect(inbox[a].unread, 0);
      expect((await personas.switchTo(b)).ok, isTrue);
      expect(chatClient, same(second));
      await sessions.pause();
      await sessions.closeTransports();
      expect(first.connected, isFalse);
      await sessions.prepare(reload: true);
      final restored = chatClient;
      await restored.connect();
      expect(restored.offlineReason, isNull, reason: log());
      expect(
        restored.messages.map((m) => m.text).join(),
        isNot(contains('石榴')),
      );
      expect(restored.messages.last.text, contains('春雨'));
      expect(
        File('$root/user/desktop-roles/role-$b/user/emotion.db').existsSync(),
        isTrue,
      );
      final wrong = await personas.switchTo('missing-role');
      expect(wrong.ok, isFalse);
      expect(chatClient, same(restored));
      expect(restored.connected, isTrue);
      expect(saved, b);
      expect(
        File('$root/sessions/desktop/role-missing-role/current.txt')
            .existsSync(),
        isFalse,
      );
    }, skip: runtime == null ? '须提供 ONDRA_TEST_RUNTIME 的本地内核' : false);
  }
}
