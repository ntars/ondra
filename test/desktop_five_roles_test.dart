@Timeout(Duration(minutes: 10))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/app/keychain.dart';
import 'package:ondra/app/model_api_connection_io.dart';
import 'package:ondra/app/notifier.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/desktop_sessions_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/role_inbox.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/desktop_model_pool_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/stdio_transport_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_source_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/persona_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/profile_config_io.dart';

import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/reply_window.dart';

import 'support/desktop_role_fixture.dart';
import 'support/role_bundle.dart';

const _ids = ['oh-jingjing', 'spring-rain', 'tea', 'kite', 'island'];
String _note(String id, int n) => '信件〔$id/$n〕';
String _reply(String id, int n) => '回信〔$id/$n〕';
String _fact(String id) => '用户发来标有 $id 的信件';

Future<void> _checkPrivateMemories(String database) async {
  for (final id in _ids) {
    final snapshot = await loadMemorySnapshot(dbPath: database, personaId: id);
    expect(snapshot.note, isNull);
    expect(snapshot.facts.map((fact) => fact.text), [_fact(id)]);
    final factId = snapshot.facts.single.id;
    for (final viewer in _ids) {
      // 即使知道另一张卡片的 ID，也不能查到那份记忆的正文或原文。
      final versions = await loadMemoryHistory(
        factId,
        dbPath: database,
        personaId: viewer,
      );
      if (viewer != id) {
        expect(versions, isEmpty, reason: '$viewer 看到了 $id 的记忆详情');
        continue;
      }
      expect(versions.single.text, _fact(id));
      final source = versions.single.sources.single;
      expect(source.role, 'user');
      expect(source.quote, _note(id, 1));
    }
  }
}

void main() {
  final runtime = Platform.environment['ONDRA_TEST_RUNTIME'];
  final stress = Platform.environment['ONDRA_FIVE_STRESS'] == '1';
  test('五人共用自定义 API，排队、交错回包、断线和重启后校验原话及会话归属', () async {
    final home = await Directory.systemTemp.createTemp('ondra-five-');
    final root = '${home.path}/.ondra';
    final dsh = '$root/dsh';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final endpoint = 'http://127.0.0.1:${server.port}';
    final exe = '$runtime/${Platform.isWindows ? "node.exe" : "node"}';
    final saved = chatClient;
    final gates = <String, Completer<void>>{};
    final received = <String>[];
    final extractions = <String>[];
    final sessions = <String, String>{};
    final transports = <String, StdioDshTransport>{};
    final inbox = RoleInbox();
    final [a, b, c, d, e] = _ids;
    final extra = '补充〔$b/1〕';
    var now = DateTime.now();
    late DesktopModelPool pool;
    DesktopChats? running;
    final previousConfig = debugProfileConfigFileOverride;
    final previousKeys = Keychain.debugDshHomeOverride;
    final previousProbe = Notifier.probe;
    debugProfileConfigFileOverride = '$dsh/profiles/ondra/cordis.patch.yml';
    Keychain.debugDshHomeOverride = dsh;
    Notifier.probe = NotifierProbe();
    addTearDown(() async {
      for (final gate in gates.values) {
        if (!gate.isCompleted) gate.complete();
      }
      foregroundChat.value = saved;
      try {
        await running?.shutdown();
      } finally {
        debugProfileConfigFileOverride = previousConfig;
        Keychain.debugDshHomeOverride = previousKeys;
        Notifier.probe = previousProbe;
        await server.close(force: true);
        await home.delete(recursive: true);
      }
    });
    String tail() {
      final log = File('$root/logs/transport.log');
      return log.existsSync()
          ? log.readAsLinesSync().reversed.take(12).join('\n')
          : '';
    }

    Future<void> until(bool Function() condition) async {
      final watch = Stopwatch()..start();
      while (!condition()) {
        if (watch.elapsed > const Duration(seconds: 15)) {
          fail('等待超时，已收到 $received\n${tail()}');
        }
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }

    // Keep the stock profile and exercise the real Magpie route selected in settings.
    final copy = await Process.run(exe, [
      '-e',
      "require('node:fs').cpSync(process.argv[1], process.argv[2], {recursive: true})",
      Directory('plugin-profile').absolute.path,
      '$dsh/profiles/ondra',
    ]);
    expect(copy.exitCode, 0, reason: copy.stderr.toString());
    const model = 'five-local';
    await ModelApiConnection(
      '$endpoint/v1',
      model,
    ).save('test-only', dshHome: dsh);
    for (final id in _ids.skip(1)) {
      final dir = Directory('$root/personas/$id')..createSync(recursive: true);
      File('${dir.path}/meta.json')
          .writeAsStringSync(jsonEncode({'slug': id, 'name': '来客-$id'}));
      File('${dir.path}/SKILL.md')
          .writeAsStringSync('# 来客-$id\n\n你在花店上班。你的名牌上写着【$id】。');
    }

    final signal = RegExp(r'信件〔([a-z-]+)/(\d+)〕');
    var inFlight = 0;
    var peak = 0;
    Future<void> handle(HttpRequest request) async {
      final out = request.response;
      if (!request.uri.path.endsWith('/chat/completions')) {
        out.write('{"data":[]}');
        await out.close();
        return;
      }
      final data = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      expect(data['model'], model);
      Future<void> reply(String content) => answerRole(
        out,
        content,
        model: model,
        stream: data['stream'] == true,
      );
      final messages = data['messages'] as List;
      // The desktop adapter can append extra instructions after the user turn.
      final users = messages
          .where((m) => m['role'] == 'user')
          .map((m) => m['content'])
          .toList();
      final match = signal.allMatches(jsonEncode(users)).lastOrNull;
      if (match == null) {
        await reply('{}');
        return;
      }
      final id = match[1]!, turn = int.parse(match[2]!);
      final note = _note(id, turn);
      final prompt = jsonEncode(messages);
      expect(_ids, contains(id));
      for (final other in _ids.where((other) => other != id)) {
        expect(prompt, isNot(contains('〔$other/')));
        expect(prompt, isNot(contains('【$other】')));
      }
      // 提炼只接收同一角色的引文和前情，不包含聊天用的人设名牌。
      // 按提炼接口的事实和证据结构识别请求，避免依赖提示词开头的措辞。
      final system = messages.first['content'].toString();
      if (messages.first['role'] == 'system' &&
          system.contains('"facts"') &&
          system.contains('"messageIndex"') &&
          system.contains('"evidence"')) {
        expect(prompt, contains('[0] USER: ${_note(id, 1)}'));
        expect(prompt, contains(_reply(id, 1)));
        extractions.add(id);
        await reply(
          jsonEncode({
            'facts': [
              {
                'subject': 'user',
                'purpose': 'episode',
                'category': 'event',
                'text': _fact(id),
                'evidence': [
                  {'messageIndex': 0, 'quote': _note(id, 1)},
                ],
              },
            ],
          }),
        );
        return;
      }
      if (id != a) expect(prompt, contains('【$id】'));
      if (turn > 1) expect(prompt, contains(_note(id, 1)));
      if (turn == 1) {
        expect(jsonEncode(users), id == b ? contains(extra) : isNot(contains(extra)));
      }
      expect(prompt, isNot(contains('ondraSentAt')));
      received.add(note);
      inFlight++;
      if (inFlight > peak) peak = inFlight;
      try {
        await gates[note]?.future;
        await reply(_reply(id, turn));
      } on SocketException {
        // The interrupted request loses its loopback peer before we release it.
        if (note != _note(e, 99)) rethrow;
      } finally {
        inFlight--;
      }
    }

    server.listen((request) async {
      try {
        await handle(request);
      } catch (_) {
        // 断言失败也要结束请求，避免其他内核一直占用或等待模型名额。
        await request.response.close().catchError((Object _) {});
        rethrow;
      }
    });

    late PersonaClient personas;
    late DesktopChats chats;
    Future<void> start() async {
      personas = PersonaClient(
        home: root,
        bundle: RoleBundle({a: '哦鲸鲸'}),
        configReader: readProfileConfigField,
        configWriter: writeProfileConfigField,
      );
      await personas.load();
      expect(
        personas.packs.map((p) => p.id),
        unorderedEquals(_ids),
        reason: personas.error,
      );
      StdioDshTransport create(DesktopModelPool admission, String id) {
        pool = admission;
        return transports[id] = roleTransport(
          pool: pool,
          runtime: runtime!,
          home: home,
          endpoint: endpoint,
          mode: 'five',
        );
      }

      chats = DesktopChats(personas, create, inbox: inbox, now: () => now);
      running = chats;
      await chats.prepare(reload: false);
      await chatClient.connect();
      expect(chatClient.connected, isTrue, reason: tail());
    }

    void check(String id) {
      expect(personas.active.id, id);
      expect(
        readProfileConfigField('persona-loader', 'active-persona') ??
            readProfileConfigField('persona-loader', 'activePersona'),
        id,
      );
      expect(chatClient.desktopScope?.id, id);
      expect(
        transports.values.where((t) => t.isConnected).length,
        lessThanOrEqualTo(3),
      );
      final session = transports[id]!.sessionId!;
      expect(sessions.putIfAbsent(id, () => session), session);
      expect(sessions.values.toSet(), hasLength(sessions.length));
      expect(chatClient.desktopScope!.sessions(), {session});
      for (final other in _ids.where((other) => other != id)) {
        expect(
          chatClient.messages.map((m) => m.text).join(),
          isNot(contains('〔$other/')),
        );
      }
    }

    final hot = <int>[], cold = <int>[];
    Future<ChatClient> switchTo(String id) async {
      now = now.add(const Duration(seconds: 1));
      final samples = transports[id]?.isConnected == true ? hot : cold;
      final timer = Stopwatch()..start();
      final result = await personas.switchTo(id);
      samples.add(timer.elapsedMilliseconds);
      expect(result.ok, isTrue, reason: '${result.message} ${tail()}');
      check(id);
      return chatClient;
    }

    Future<void> send(ChatClient client, String id, int turn) async {
      expect(
        await client.send(_note(id, turn)),
        SendOutcome.sent,
        reason: tail(),
      );
      expect(client.messages.last.text, _reply(id, turn));
    }

    Future<Map<String, dynamic>> week(String id) async {
      final value = await chatClient.dailyLife({'action': 'week'});
      expect(value['personaId'], id);
      return value;
    }

    Future<void> checkSchedule(String id) async {
      final view = await week(id);
      expect(view['supplementShared'], isFalse);
      expect(view['autoSupplement'], id != b);
      expect((view['rules'] as List).map((rule) => rule['title']), [
        '私有日程-$id',
      ]);
    }

    Future<void> saveSchedule(String id) async {
      final value = await week(id);
      expect(value['rules'], isEmpty);
      final saving = chatClient.dailyLife({
        'action': 'save',
        'personaId': id,
        'revision': value['revision'],
        'weekStart': value['weekStart'],
        'rules': [
          {
            'scope': 'daily',
            'title': '私有日程-$id',
            'place': '花店',
            'start': '16:00',
            'end': '17:00',
          },
        ],
      });
      if (id == a) await expectLater(chats.pause(), throwsStateError);
      expect((await saving)['personaId'], id);
      await checkSchedule(id);
    }

    Future<void> toggle(String id, String action, bool enabled) async {
      final view = await week(id);
      await chatClient.dailyLife({
        'action': action,
        'personaId': id,
        'revision': view['revision'],
        'weekStart': view['weekStart'],
        'enabled': enabled,
      });
    }

    await start();
    check(a);
    final first = chatClient;
    await saveSchedule(a);
    await switchTo(b);
    await expectLater(first.dailyLife({'action': 'week'}), throwsStateError);
    await toggle(b, 'auto-supplement', false);
    await saveSchedule(b);
    await toggle(b, 'auto-supplement-sharing', true);
    await switchTo(a);
    final shared = await week(a);
    expect(shared['supplementShared'], isTrue);
    expect(shared['autoSupplement'], isFalse);
    await toggle(a, 'auto-supplement-sharing', false);
    await checkSchedule(a);
    for (final note in [_note(a, 1), _note(b, 1), _note(e, 99)]) {
      gates[note] = Completer<void>();
    }
    final turnA = send(first, a, 1);
    await until(() => received.contains(_note(a, 1)));
    final second = await switchTo(b);
    await checkSchedule(b);
    // Leave B during its quiet window. The two bubbles stay with B even
    // though C is the foreground character when its first prompt is made.
    final turnB = second.send(_note(b, 1), wait: ReplyWait.brief);
    expect(await second.send(extra, wait: ReplyWait.brief), SendOutcome.queued);
    final third = await switchTo(c);
    await until(() => received.contains(_note(b, 1)));
    await saveSchedule(c);
    final turnC = send(third, c, 1);
    await until(() => pool.hasRequests(c));
    expect(received, [_note(a, 1), _note(b, 1)]);
    await expectLater(chats.pause(), throwsStateError);
    final switching = switchTo(d);
    expect((await personas.switchTo(e)).ok, isFalse);
    gates[_note(b, 1)]!.complete();
    await Future.wait([turnB.then((outcome) => expect(outcome, SendOutcome.sent)), turnC]);
    expect(second.messages.last.text, _reply(b, 1));
    final fourth = await switching;
    expect(first.busy, isTrue);
    gates[_note(a, 1)]!.complete();
    await turnA;
    expect(inbox[a].unread, 1);
    expect(inbox[b].unread, 1);
    expect(peak, 2);
    expect(fourth.messages, isEmpty);
    await saveSchedule(d);
    await send(fourth, d, 1);
    final fifth = await switchTo(e);
    await saveSchedule(e);
    await send(fifth, e, 1);
    expect(sessions, hasLength(5));

    // A real kernel disconnect while a background turn is still waiting for HTTP.
    final broken = fifth.send(_note(e, 99));
    await until(() => received.contains(_note(e, 99)));
    await switchTo(d);
    transports[e]!.dispose();
    expect(await broken, SendOutcome.failed);
    await fifth.closeTransport();
    gates[_note(e, 99)]!.complete();
    expect(fifth.takeFailedDraft()?.text, _note(e, 99));
    now = now.add(const Duration(seconds: 35));
    await chats.checkBackground();
    expect(transports[e]!.isConnected, isTrue, reason: tail());
    expect(transports[e]!.sessionId, sessions[e]);
    expect(received.where((text) => text == _note(e, 99)), hasLength(1));
    expect(chatClient, same(fourth));
    expect(inbox[e].unread, 0);
    await inbox.pauseBackground!(b, true);
    await Future.wait([chats.shutdown(), chats.shutdown()]);
    running = null;
    transports.clear();
    inbox.reset();
    foregroundChat.value = saved;

    await start();
    check(d);
    expect(inbox[a].unread, 1);
    expect(inbox[b].unread, 1);
    expect(inbox[b].muted, isTrue);
    final rounds = stress ? 12 : 2;
    for (var turn = 2; turn <= rounds; turn++) {
      for (final id in [b, a, e, c, d]) {
        final previous = chatClient;
        final client = await switchTo(id);
        if (turn > 2) {
          // 每次唤醒之后再往返一次，应直接复用刚刚在线的两个会话。
          expect(await switchTo(previous.desktopScope!.id), same(previous));
          expect(await switchTo(id), same(client));
        }
        await checkSchedule(id);
        expect(client.messages.map((m) => m.text), [
          for (var n = 1; n < turn; n++) ...[
            _note(id, n),
            if (id == b && n == 1) extra,
            _reply(id, n),
            if (id == e && n == 1) ...[_note(e, 99), '上次未收到回复，未自动重发。'],
          ],
        ]);
        expect(inbox[id].unread, 0);
        await send(client, id, turn);
        await client.lastPersist;
      }
    }
    if (stress) {
      await until(() => extractions.toSet().length == _ids.length);
      expect(extractions, unorderedEquals(_ids));
      await until(() => _ids.every((id) => !pool.hasRequests(id)));
    }
    await chats.pause();
    await chats.closeTransports();
    expect(
      Directory(dsh).listSync().where(
        (f) => f.uri.pathSegments.any(
          (s) => s.startsWith('.desktop-') || s.endsWith('.endpoint'),
        ),
      ),
      isEmpty,
    );
    final expected = [
      for (final id in _ids)
        for (var n = 1; n <= rounds; n++) _note(id, n),
    ];
    expect(received, unorderedEquals([...expected, _note(e, 99)]));
    final result = await Process.run(exe, [
      '-e',
      """const db = new (require('node:sqlite').DatabaseSync)(process.argv[1], {readOnly: true});
      const rows = db.prepare("SELECT text,meta FROM memory_raw WHERE role='user' AND text LIKE '信件〔%'").all();
      console.log(JSON.stringify(rows.map(r=>[r.text,JSON.parse(r.meta).historyOwner])));
      db.close();""",
      '$root/user/ondra.db',
    ], stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    final delivered = <String>[];
    for (final row in jsonDecode(result.stdout) as List) {
      final text = row[0] as String;
      final id = signal.firstMatch(text)![1]!;
      expect(row[1]['personaId'], id);
      expect(row[1]['sessionId'], sessions[id]);
      if (text != _note(e, 99)) delivered.add(text);
    }
    expect(delivered, unorderedEquals([
      for (final note in expected) note == _note(b, 1) ? '$note\n$extra' : note,
    ]));
    if (stress) {
      await _checkPrivateMemories('$root/user/ondra.db');
      for (final (label, values) in [('hot', hot), ('cold', cold)]) {
        values.sort();
        final p95 = values[(values.length * 0.95).ceil() - 1];
        // ignore: avoid_print
        print(
          '$label switches: ${values.length}, median ${values[values.length ~/ 2]} ms, '
          'p95 $p95 ms, max ${values.last} ms',
        );
      }
    }
  }, skip: runtime == null ? '需要随包桌面运行时' : false);
}
