@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/app/notifier.dart';
import 'package:ondra/app/prefs.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';

import 'support/desktop_role_fixture.dart';

void main() {
  final runtime = Platform.environment['ONDRA_TEST_RUNTIME'];
  const parts = ['昨天收拾房间的时候，落了一身灰。', '抽屉后面还藏着好多年前的信。', '蓝风筝在阁楼第三个柜子里。'];
  for (final count in [1, 2, 3]) {
    final restart = count == 2;
    final stop = count < parts.length;
    final action = switch (count) {
      1 => '第一条显示时立刻停止并追问',
      2 => '第二条后停止并重启内核',
      _ => '三条正常发完',
    };
    test('$action，界面、内核原话和下一轮请求一致', () async {
      final home = await Directory.systemTemp.createTemp('ondra-bubbles-');
      final model = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final origin = 'http://127.0.0.1:${model.port}';
      final node = '$runtime/${Platform.isWindows ? 'node.exe' : 'node'}';
      final probe = Notifier.probe;
      setPrefHome(home.path);
      Notifier.probe = NotifierProbe();
      ChatClient? current;
      final prompts = <String>[];
      try {
        model.listen((request) async {
          if (!request.uri.path.endsWith('/chat/completions')) {
            request.response.write('{"data":[]}');
            await request.response.close();
            return;
          }
          final body = jsonDecode(await utf8.decoder.bind(request).join());
          prompts.add(jsonEncode(body['messages']));
          await answerRole(
            request.response,
            prompts.length == 1 ? parts.join('\n') : '我刚才在讲收拾东西的事。',
            usage: const {
              'prompt_tokens': 21,
              'completion_tokens': 13,
              'total_tokens': 34,
            },
          );
        });
        final setup = await Process.run(node, [
          'test/support/desktop_proactive_profile.mjs',
          home.path,
          '$origin/v1',
          'gate-off',
        ]);
        expect(setup.exitCode, 0, reason: setup.stderr.toString());
        Future<ChatClient> open() async {
          final transport = roleTransport(
            runtime: runtime!,
            home: home,
            endpoint: origin,
            mode: 'gate-off',
          );
          final history = transport.preparePersona('oh-jingjing')!;
          final chat = current = ChatClient(
            transport: transport,
            history: history,
          );
          await chat.restoreHistory();
          await chat.connect();
          expect(chat.connected, isTrue, reason: chat.offlineReason);
          return chat;
        }

        var chat = await open();
        const question = '跟我讲讲昨天收拾房间的事';
        final visible = [question, ...parts.take(count)];
        if (stop) {
          void stopWhenVisible() {
            if (chat.messages.last.text != parts[count - 1]) return;
            chat.removeListener(stopWhenVisible);
            if (restart) {
              // Wait until the next block is in flight but still in its display gap.
              Timer(const Duration(milliseconds: 40), chat.stop);
            } else {
              chat.stop();
            }
          }

          chat.addListener(stopWhenVisible);
        }
        expect(
          await chat.send(question),
          stop ? SendOutcome.stopped : SendOutcome.sent,
        );
        expect(chat.messages.map((m) => m.text), visible);
        if (restart) {
          final session = chat.sessionId;
          await chat.closeTransport();
          chat.dispose();
          current = null;
          chat = await open();
          expect(chat.sessionId, session);
          expect(chat.messages.map((m) => m.text), visible);
        }
        expect(await chat.send('刚才提到什么了？'), SendOutcome.sent);
        expect(prompts, hasLength(2));
        if (!restart) expect(chat.usage.totalTokens, 68);
        final rows = await Process.run(node, [
          '--input-type=module',
          '-e',
          "import { DatabaseSync } from 'node:sqlite'; "
              "const db = new DatabaseSync(process.argv[1], {readOnly:true}); "
              "console.log(JSON.stringify(db.prepare(\"SELECT text FROM memory_raw "
              "WHERE role='assistant' ORDER BY rowid LIMIT 1\").get())); db.close();",
          '${home.path}/.ondra/user/ondra.db',
        ], stdoutEncoding: utf8);
        expect(rows.exitCode, 0, reason: rows.stderr.toString());
        final raw = jsonDecode(rows.stdout as String)['text'] as String;
        for (final text in parts) {
          final expected = visible.contains(text)
              ? contains(text)
              : isNot(contains(text));
          expect(raw, expected);
          expect(prompts.last, expected);
        }
      } finally {
        await current?.closeTransport();
        current?.dispose();
        Notifier.probe = probe;
        setPrefHome(null);
        await model.close(force: true);
        await home.delete(recursive: true);
      }
    }, skip: runtime == null ? '请设置 ONDRA_TEST_RUNTIME 为随包内核目录' : false);
  }
}
