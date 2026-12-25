@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/app/notifier.dart';
import 'package:ondra/app/prefs.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/reply_window.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/stdio_transport_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/settings_client.dart';

import 'support/desktop_role_fixture.dart';

void main() {
  final runtime = Platform.environment['ONDRA_TEST_RUNTIME'];
  test('同一内核正常聊天、单轮文本、命中规则及关闭诊断互不干扰', () async {
    final home = await Directory.systemTemp.createTemp('ondra-inspect-');
    final model = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = 'http://127.0.0.1:${model.port}';
    final probe = Notifier.probe;
    setPrefHome(home.path);
    Notifier.probe = NotifierProbe();
    StdioDshTransport? transport;
    ChatClient? client;
    final calls = <String>[];
    final prompts = <String, String>{};
    final requests = <String, String>{};
    try {
      model.listen((request) async {
        final response = request.response;
        if (!request.uri.path.endsWith('/chat/completions')) {
          response.write('{"data":[{"id":"group/ntars"}]}');
          await response.close();
          return;
        }
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        final messages = body['messages'] as List;
        expect(jsonEncode(body), isNot(contains('ondraInspect')));
        final query = messages
            .where((m) => m['role'] == 'user')
            .map((m) => m['content'])
            .join();
        final index = RegExp(r'代号([甲乙丙丁])')
            .allMatches(query)
            .lastOrNull
            ?.group(1);
        if (index != null) {
          calls.add(index);
          requests[index] = jsonEncode(messages);
          prompts[index] = messages
              .takeWhile(
                (m) => m['role'] == 'system' || m['role'] == 'developer',
              )
              .map((m) => m['content'])
              .join('\n\n');
        }
        final answer = switch (index) {
          '甲' => '我刚刚看完那本书。',
          '乙' => '你落下的信放在窗台了。',
          '丙' => '我现在的心情是又期待又紧张。',
          '丁' => '等会儿去吃碗热汤面。',
          _ => '{}',
        };
        await answerRole(
          response,
          answer,
          model: 'group/ntars',
          stream: body['stream'] == true,
        );
      });
      final node = '$runtime/${Platform.isWindows ? "node.exe" : "node"}';
      final seed = await Process.run(node, [
        File('test/support/desktop_daily_life_profile.mjs').absolute.path,
        home.path,
        '$origin/v1',
      ]);
      expect(seed.exitCode, 0, reason: seed.stderr.toString());
      final patch = File('${home.path}/.ondra/dsh/profiles/ondra/cordis.patch.yml');
      const entry = "name: '@ondra/cordis-plugin-ondra-prompt-inject'";
      patch.writeAsStringSync(patch.readAsStringSync().replaceFirst(
        entry, '$entry\n      config:\n        timeMode: real',
      ));
      transport = StdioDshTransport(
        binary: node,
        binaryArgs: [
          '--require',
          File('test/support/desktop_daily_life_clock.cjs').absolute.path,
          '$runtime/dsh/lib/bin.js',
          '--patch',
          '$runtime/security.patch.yml',
        ],
        environment: {
          for (final key in [
            'SystemRoot',
            'WINDIR',
            'ComSpec',
            'PATH',
            'TEMP',
            'TMP',
            'PATHEXT',
          ])
            if (Platform.environment[key] case final String value) key: value,
          for (final key in ['HOME', 'USERPROFILE', 'APPDATA', 'LOCALAPPDATA'])
            key: home.path,
          'ONDRA_HOME': '${home.path}/.ondra',
          'ONDRA_TEST_MODEL_ORIGIN': origin,
          'MAGPIE_API_KEY': 'fixture-only',
        },
        inheritLoginShellEnvironment: false,
        turnTimeout: const Duration(seconds: 20),
      );
      client = ChatClient(
        transport: transport,
        history: JsonlChatHistoryStore(path: '${home.path}/history.jsonl'),
      );
      await client.connect();
      expect(client.connected, isTrue, reason: client.offlineReason);
      final log = client.inspection;
      expect(await client.send('代号甲'), SendOutcome.sent);
      expect(log.turns, isEmpty);
      final session = client.sessionId;
      expect(await settingsClient.set('about.developerMode', true), isTrue);
      expect((await transport.readPluginStatus())?['inspection'], isNull);
      final current =
          (await client.readInspectionStatus())?['inspection'] as Map;
      expect(current['memory'], greaterThan(0));
      expect(current['uptime'], isNonNegative);
      expect(current['life']['energy'], isA<num>());
      final contact = current['contact'] as Map;
      expect(contact['cap'], isA<num>());
      expect(contact['dayCap'], isA<num>());
      expect(contact['start'], matches(RegExp(r'^\d\d:\d\d$')));
      expect(contact['end'], matches(RegExp(r'^\d\d:\d\d$')));
      final next = (await client.readInspectionStatus())?['inspection'] as Map;
      expect(next['contact'], contact);
      expect(next['life'], current['life']);
      expect(current['filter']['reviewEnabled'], isFalse);
      expect(current['recall']['fuse'], isA<String>());
      expect(jsonEncode(current), isNot(contains('fixture-only')));
      log.arm(true);
      final first = client.send('代号乙', wait: ReplyWait.brief);
      expect(await client.send('信还在吗', wait: ReplyWait.brief), SendOutcome.queued);
      expect(await first, SendOutcome.sent);
      expect(requests['乙'], contains(r'代号乙\n信还在吗'));
      expect(requests['乙'], contains('用户消息 2 收到于'));
      expect(requests['乙'], isNot(contains('ondraSentAt')));
      expect(log.armed, isFalse);
      final turn = log.turns.single;
      final reply = client.messages.last;
      expect(client.inspectionFor(reply), same(turn));
      expect(turn.sessionId, session);
      expect(turn.firstVisible, isNotNull);
      final prompt = prompts['乙']!;
      expect(prompt, isNotEmpty);
      expect(turn.parts('request'), hasLength(1));
      expect(turn.last('request')?['systemChars'], prompt.length);
      expect(
        turn.last('request')?['system'],
        startsWith(prompt.substring(0, 32)),
      );
      expect(turn.last('request')?['input'], contains('代号乙'));
      expect(turn.last('request')?['input'], contains('信还在吗'));
      expect(turn.last('request')?['memory'], isA<Map>());
      expect(turn.last('request')?['emotion'], isA<Map>());
      expect(jsonEncode(turn.reports), isNot(contains('fixture-only')));
      expect(turn.last('response')?['raw'], contains('窗台'));
      expect(turn.last('filter')?['regenerate'], false);
      expect(turn.last('review')?['reason'], 'disabled');
      expect(client.messages.last.text, contains('窗台'));
      expect(await client.send('代号丙'), SendOutcome.failed);
      final failed = log.turns.first;
      expect(failed.last('request')?['systemChars'], prompts['丙']!.length);
      expect(failed.last('request')?['system'], isNull);
      expect(failed.last('filter')?['regenerate'], true);
      expect(failed.last('filter')?['after'], 0);
      final failure = client.messages.last;
      expect(failure.role, ChatRole.system);
      expect(client.inspectionFor(failure), same(failed));
      expect(client.inspectionFor(reply), same(turn));
      expect(failed.failure, '「情绪表达」检查移除了剩余正文');
      expect(log.events.first.detail, failed.failure);
      expect(jsonEncode(failed.reports), contains('label-statement'));
      expect(jsonEncode(failed.reports), isNot(contains('心情是')));
      expect(await settingsClient.set('about.developerMode', false), isTrue);
      expect(await client.readInspectionStatus(), isNull);
      expect(client.inspectionFor(failure), isNull);
      expect(client.inspectionFor(reply), isNull);
      expect(turn.last('request')?['input'], isNull);
      expect(log.turns, isEmpty);
      expect(await client.send('代号丁'), SendOutcome.sent);
      expect(client.sessionId, session);
      expect(client.messages.last.text, contains('热汤面'));
      expect(calls, ['甲', '乙', '丙', '丁']);
      await client.lastPersist;
      final history = await File('${home.path}/history.jsonl').readAsString();
      expect(history, isNot(contains('ondra.inspection')));
      expect(history, isNot(contains('label-statement')));
    } finally {
      await settingsClient.set('about.developerMode', false);
      await transport?.close();
      client?.dispose();
      Notifier.probe = probe;
      setPrefHome(null);
      await model.close(force: true);
      await home.delete(recursive: true);
    }
  }, skip: runtime == null ? '请设置 ONDRA_TEST_RUNTIME 为随包内核目录' : false);
}
