@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/reply_window.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/stdio_transport_io.dart';

const first = '翻那本旧书的时候掉出来一张蓝色车票，我正要把它夹回原来的地方，翻到背面才发现上头画了一只没画完的鸭子。';
const second = '旁边还写着「你猜这是什么？」';
const third = '我差点看成了鹅';
const continuation = '后来我把那张蓝色车票夹回扉页了。';
const openingCue = '【主动联系】';
const sceneCue = '【场景与表达】';
const bagAction = '（又翻了一遍书包，\n  把空空的包底亮出来。）';
const bookLine = '「我来还书，书没带。」';
const replyCue = '如果对方接着问你刚才主动说的事';
const shareCue = '角色 Skill 没写分享方式时';
const chatCue = '【接话参考】';

String systemText(List<dynamic> messages) => messages
    .lastWhere((m) => m['role'] == 'system')['content']
    .toString();

void main() {
  final runtime = Platform.environment['ONDRA_TEST_RUNTIME'];
  for (final mode in [
    'delivery',
    'change-topic',
    'interrupt',
    'interrupt-brief',
    'empty',
    'stranger',
    'quiet',
    'cooling',
    'failure',
    'skip',
    'delivery-retry',
    'damaged-life-on-resume',
    'daily-life',
    'daily-flow',
    'daily-share',
    'daily-extension-off',
    'legacy-off',
    'gate-off',
    'topics-off',
    'pause-while-drafting',
    'paused-reminder',
    'self-reminder',
    'settled-while-drafting',
    'deadline',
    'deadline-topics-off',
    'deadline-extension-off',
    'deadline-plan',
    'deadline-quiet',
    'deadline-muted',
    'deadline-cancel',
    'deadline-decline',
    'deadline-decline-brief',
  ]) {
    test(
      'desktop proactive / $mode',
      () async {
        final home = await Directory.systemTemp.createTemp(
          'ondra-proactive-$mode-',
        );
        final model = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final url = 'http://127.0.0.1:${model.port}';
        final requests = <List<dynamic>>[];
        final offeredTools = <List<dynamic>>[];
        final drafting = Completer<void>();
        final release = Completer<void>();
        var evidence = false;
        StdioDshTransport? transport;
        ChatClient? client;
        try {
          model.listen((request) async {
            if (!request.uri.path.endsWith('/chat/completions')) {
              request.response.write('{"data":[]}');
              await request.response.close();
              return;
            }
            final data = jsonDecode(await utf8.decoder.bind(request).join());
            final messages = data['messages'] as List;
            offeredTools.add((data['tools'] as List?) ?? const []);
            requests.add(messages);
            final last = messages
                .skip(messages.lastIndexWhere((m) => m['role'] == 'assistant') + 1)
                .where((m) => m['role'] == 'user')
                .map((m) => m['content'].toString())
                .join('\n');
            final resumed = mode == 'damaged-life-on-resume' && requests.length > 1;
            final isHuman = last.contains('后来呢') || last.contains('我到家了') ||
                last.contains('书还了吗') || last.contains('面试材料不用提醒我了') ||
                (resumed && requests.length == 2) ||
                (mode.startsWith('deadline') && requests.length == 1);
            if (!drafting.isCompleted && !isHuman) drafting.complete();
            if (!isHuman && (mode.startsWith('interrupt') || mode == 'pause-while-drafting' || mode == 'settled-while-drafting' ||
                mode == 'deadline-cancel')) {
              await release.future;
            }
            if (mode == 'failure') {
              request.response.statusCode = 503;
              request.response.write(
                '{"error":{"message":"fixture unavailable"}}',
              );
              await request.response.close();
              return;
            }
            String candidateId(String text) {
              // DSH may append runtime context, including a working directory.
              final line = last.split('\n').firstWhere((s) => s.startsWith('[{"id":'));
              final candidates = jsonDecode(line) as List;
              return candidates.singleWhere(
                (item) => item['text'].toString().contains(text),
              )['id'] as String;
            }
            final response = mode.startsWith('deadline') || resumed
                ? (isHuman ? '好，等你发。' : '对了，面试材料现在方便发吗？')
                : mode == 'daily-share'
                ? jsonEncode({
                    'action': 'send',
                    'id': candidateId('忘带要还的书'),
                    'segments': [bagAction, bookLine],
                  })
                : last.contains('按角色和用户要求拟生活表')
                ? jsonEncode({
                    'upsert': [{
                      'title': '还书', 'place': '图书馆', 'start': '15:00', 'end': '16:00',
                      'scope': 'date', 'date': '2026-12-08', 'needsResult': true,
                    }],
                    'remove': [],
                  })
                : last.contains('书还了吗')
                ? '还没，本来想今天去的。'
                : last.contains('替你选照片')
                ? '把候选的几张发我吧。'
                : last.contains('记得带面试材料')
                ? '面试材料记得带。'
                : isHuman
                ? (last.contains('后来呢') ? continuation : '到家就好。')
                : jsonEncode(mode == 'skip'
                    ? {'action': 'skip'}
                    : {'action': 'send', 'id': candidateId('蓝色车票'), 'segments': ['$first$second', third]});
            try {
              final out = request.response;
              out.headers.contentType = ContentType(
                'text',
                'event-stream',
                charset: 'utf-8',
              );
              for (final choice in [
                {
                  'delta': {'role': 'assistant', 'content': response},
                  'finish_reason': null,
                },
                {'delta': <String, dynamic>{}, 'finish_reason': 'stop'},
              ]) {
                out.write(
                  'data: ${jsonEncode({
                    'id': 'local',
                    'object': 'chat.completion.chunk',
                    'created': 1,
                    'model': 'group/ntars',
                    'choices': [
                      {'index': 0, ...choice},
                    ],
                  })}\n\n',
                );
              }
              out.write('data: [DONE]\n\n');
              await out.close();
            } on SocketException {
              /* user interrupted an in-flight model request */
            }
          });
          final exe = '$runtime/${Platform.isWindows ? 'node.exe' : 'node'}';
          final setup = await Process.run(exe, [
            File('test/support/desktop_proactive_profile.mjs').absolute.path,
            home.path,
            '$url/v1',
            mode,
          ]);
          expect(setup.exitCode, 0, reason: setup.stderr.toString());
          late JsonlChatHistoryStore history;
          Future<void> open() async {
            transport = StdioDshTransport(
              desktopProactive: true,
              binary: exe,
              binaryArgs: [
                '--require',
                File('test/support/desktop_proactive_clock.cjs').absolute.path,
                '$runtime/dsh/lib/bin.js',
                '--patch',
                '$runtime/security.patch.yml',
              ],
              environment: {
                for (final k in [
                  'SystemRoot',
                  'WINDIR',
                  'ComSpec',
                  'PATH',
                  'TEMP',
                  'TMP',
                  'PATHEXT',
                ])
                  if (Platform.environment[k] case final String v) k: v,
                'HOME': home.path,
                'USERPROFILE': home.path,
                'APPDATA': home.path,
                'LOCALAPPDATA': home.path,
                'ONDRA_HOME': '${home.path}/.ondra',
                'ONDRA_FIXTURE_MODE': mode,
                'ONDRA_FIXTURE_ENDPOINT': url,
                'MAGPIE_API_KEY': 'fixture-only',
              },
              inheritLoginShellEnvironment: false,
              turnTimeout: const Duration(seconds: 15),
            );
            history = transport!.preparePersona('oh-jingjing')! as JsonlChatHistoryStore;
            client = ChatClient(transport: transport, history: history);
            await client!.restoreHistory();
            await client!.connect();
            expect(client!.offlineReason, isNull);
          }

          final ledger = File('${home.path}/.ondra/user/proactive-state.json');
          final failedWrite = Directory('${ledger.path}.tmp');
          if (mode == 'delivery-retry') await failedWrite.create();
          await open();
          if (mode.startsWith('deadline')) {
            final advance = File('${home.path}/.ondra/fixture-minutes');
            final quota = File('${home.path}/.ondra/user/proactive-quota.json');
            Future<Map<String, dynamic>> snapshot({bool cancel = false}) async {
              final result = await Process.run(exe, [
                '--input-type=module', '-e',
                "import {DatabaseSync} from 'node:sqlite'; const db=new DatabaseSync(process.argv[1]); "
                "if(process.argv[2]==='cancel') db.exec(\"UPDATE memory_promise SET state='cancelled'\"); "
                "const row=db.prepare('SELECT due_at, reminded_at, state FROM memory_promise').get(); "
                "const used=db.prepare('SELECT sum(proactive_used) AS n FROM relationship_daily').get().n; "
                "console.log(JSON.stringify({...row, used:used??0}));",
                '${home.path}/.ondra/user/ondra.db', cancel ? 'cancel' : 'read',
              ]);
              expect(result.exitCode, 0, reason: result.stderr.toString());
              return jsonDecode(result.stdout as String) as Map<String, dynamic>;
            }
            final promise = mode == 'deadline-plan'
                ? '我答应我妈今天13:01去买菜'
                : '我答应你今天13:01把面试材料发给你';
            expect(await client!.send(promise), SendOutcome.sent);
            await Future<void>.delayed(const Duration(seconds: 3));
            expect(requests, hasLength(1));
            final before = await snapshot();
            if (mode == 'deadline-plan') {
              expect(before['state'], isNull);
              await advance.writeAsString('2');
              await Future<void>.delayed(const Duration(seconds: 3));
              final after = await snapshot();
              expect(after['state'], isNull);
              expect(after['used'], before['used']);
              expect(requests, hasLength(1));
              expect((await history.load()).records, hasLength(2));
              evidence = true;
              return;
            }
            final due = DateTime.parse('2026-12-08T05:01:00Z').millisecondsSinceEpoch;
            expect(before['due_at'], due);
            expect(before['reminded_at'], 0);
            final budgetBefore = quota.existsSync() ? quota.readAsStringSync() : null;
            final gateBefore = jsonDecode(ledger.readAsStringSync());
            if (mode.startsWith('deadline-decline')) {
              final waiting = mode.endsWith('-brief');
              final reply = client!.send(
                '面试材料不用提醒我了',
                wait: waiting ? ReplyWait.brief : ReplyWait.immediate,
              );
              if (!waiting) expect(await reply, SendOutcome.sent);
              await advance.writeAsString('2');
              if (waiting) expect(await reply, SendOutcome.sent);
              await Future<void>.delayed(const Duration(seconds: 4));
              expect(requests, hasLength(2));
              expect((await snapshot())['reminded_at'], 0);
              expect((await snapshot())['state'], 'open');
              expect((await history.load()).records.where((r) => r.deliveryId != null), isEmpty);
              evidence = true;
              return;
            }
            await advance.writeAsString('1');
            if (mode == 'deadline-muted' || mode == 'deadline-quiet') {
              await Future<void>.delayed(const Duration(seconds: 3));
              expect(requests, hasLength(1));
              expect((await snapshot())['reminded_at'], 0);
              await advance.writeAsString('7');
            }
            await drafting.future.timeout(const Duration(seconds: 15));
            expect(jsonEncode(requests.last), contains('2026-12-08 13:01'));
            expect(systemText(requests.last), contains('提醒时说清惦记的具体事项'));
            if (mode == 'deadline-cancel') {
              await snapshot(cancel: true);
              release.complete();
              await Future<void>.delayed(const Duration(seconds: 3));
              expect(client!.messages, hasLength(2));
              expect((await snapshot())['reminded_at'], 0);
              expect((await history.load()).records, hasLength(2));
            } else {
              await until(() => client!.messages.length == 3);
              expect(client!.messages.last.text, '对了，面试材料现在方便发吗？');
              final after = await snapshot();
              expect(after['state'], 'open');
              expect(after['reminded_at'], greaterThanOrEqualTo(due));
              expect(after['used'], before['used']);
              final gateAfter = jsonDecode(ledger.readAsStringSync());
              expect(gateAfter['dayCount'], 3);
              expect(gateAfter['lastUserAt'], gateBefore['lastUserAt']);
              expect(gateAfter['daySent'], 4);
              expect((gateAfter['outbox'] as List).single['key'], endsWith('|due:$due'));
              expect(quota.existsSync() ? quota.readAsStringSync() : null, budgetBefore);
              if (mode == 'deadline') {
                await transport!.close();
                client!.dispose();
                await open();
                await Future<void>.delayed(const Duration(seconds: 4));
                expect(client!.messages, hasLength(3));
                expect((await history.load()).records.where((r) => r.deliveryId != null), hasLength(1));
              }
            }
            expect(requests, hasLength(2));
          } else if (mode == 'daily-extension-off' || mode == 'legacy-off') {
            if (mode == 'daily-extension-off') {
              await expectLater(
                client!.dailyLife({'action': 'view'}),
                throwsA(isA<StateError>().having((error) => error.message, 'message', contains('每日生活'))),
              );
            }
            await Future<void>.delayed(const Duration(seconds: 3));
            expect(requests, isEmpty);
            expect(await client!.send('我到家了'), SendOutcome.sent);
            expect(client!.messages.last.text, '到家就好。');
            expect(jsonEncode(offeredTools), isNot(contains('record_life_change')));
            expect(jsonEncode(requests), isNot(contains('不应分享的旧作息笔记')));
            expect(requests, hasLength(1));
          } else if (mode == 'topics-off' || mode == 'gate-off') {
            final before = await client!.dailyLife({'action': 'view'});
            expect(before['mode'], 'enabled');
            final changed = await client!.dailyLife({
              'action': 'change', 'revision': before['revision'], 'text': '临时请假去看牙',
            });
            expect((changed['experiences'] as List).last['text'], '临时请假去看牙');
            await Future<void>.delayed(const Duration(seconds: 3));
            expect(requests, isEmpty);
            expect(await client!.send('我到家了'), SendOutcome.sent);
            expect(jsonEncode(requests.single), contains('临时请假去看牙'));
            expect(jsonEncode(offeredTools.single), contains('record_life_change'));
            expect((await client!.dailyLife({'action': 'view'}))['mode'], 'enabled');
          } else if (mode == 'pause-while-drafting') {
            await drafting.future.timeout(const Duration(seconds: 15));
            final before = await client!.dailyLife({'action': 'view'});
            await client!.dailyLife({'action': 'enable', 'enabled': false, 'revision': before['revision']});
            release.complete();
            await Future<void>.delayed(const Duration(seconds: 3));
            expect(requests, hasLength(1));
            expect((await history.load()).records, isEmpty);
            expect(client!.messages, isEmpty);
          } else if (mode == 'daily-share') {
            final view = await client!.dailyLife({'action': 'view'});
            final saved = await client!.dailyLife({
              'action': 'save', 'revision': view['revision'], 'rules': [], 'enable': true,
            });
            final first = await client!.dailyLife({
              'action': 'change', 'revision': saved['revision'], 'text': '翻过旧硬件资料',
            });
            final second = await client!.dailyLife({
              'action': 'change', 'revision': first['revision'], 'text': '走到图书馆门口才发现忘带要还的书',
            });
            expect(second['experiences'], hasLength(2));
            await until(() => client!.messages.isNotEmpty);
            expect(requests, hasLength(1));
            expect(client!.messages.map((m) => m.text), [bagAction, bookLine]);
            expect((await history.load()).records.single.segments, [bagAction, bookLine]);
            expect(offeredTools.single, isEmpty);
            expect(systemText(requests.single), contains(sceneCue));
            expect(systemText(requests.single), contains(shareCue));
            expect(systemText(requests.single), isNot(contains(chatCue)));
            final diary = await client!.dailyLife({'action': 'view'});
            final events = diary['experiences'] as List;
            expect(events[0]['disclosures'], isNull);
            expect(events[1]['disclosures'], hasLength(1));
          } else if (mode == 'daily-flow') {
            final initial = await client!.dailyLife({'action': 'week'});
            expect(initial['days'], hasLength(7));
            expect(initial['autoSupplement'], isTrue);
            final individual = await client!.dailyLife({
              'action': 'auto-supplement', 'revision': initial['revision'],
              'weekStart': initial['weekStart'], 'enabled': false,
            });
            final view = await client!.dailyLife({
              'action': 'auto-supplement-sharing', 'revision': individual['revision'],
              'weekStart': individual['weekStart'], 'enabled': true,
            });
            expect(view['autoSupplement'], isFalse);
            expect(view['supplementShared'], isTrue);
            final draft = await client!.dailyLife({
              'action': 'draft', 'revision': view['revision'],
              'weekStart': view['weekStart'], 'instruction': '今天下午要还书',
            });
            expect(requests, hasLength(1));
            expect((draft['rules'] as List).single['title'], '还书');
            expect((draft['week']['days'] as List)[1]['items'], hasLength(1));
            final saved = await client!.dailyLife({
              'action': 'save', 'revision': view['revision'], 'rules': draft['rules'],
              'weekStart': view['weekStart'], 'enable': true,
            });
            expect(((saved['days'] as List)[1]['items'] as List).single['status'], 'planned');
            expect(saved['autoSupplement'], isFalse);
            final changed = await client!.dailyLife({
              'action': 'change', 'revision': saved['revision'], 'text': '发烧请假', 'blocks': true,
            });
            expect((changed['items'] as List).single['status'], 'postponed');
            expect((changed['experiences'] as List).single['result'], '还书推迟');
            expect(await client!.send('书还了吗'), SendOutcome.sent);
            expect(jsonEncode(requests.last), contains('发烧请假'));
            expect(jsonEncode(requests.last), contains('postponed'));
            expect(client!.messages.last.text, '还没，本来想今天去的。');
            expect(requests, hasLength(2));
          } else if (['daily-life', 'paused-reminder', 'self-reminder', 'settled-while-drafting'].contains(mode)) {
            final config = await client!.dailyLife({'action': 'view'});
            expect(config['mode'], 'legacy');
            final paused = await client!.dailyLife({
              'action': 'enable', 'revision': config['revision'], 'enabled': false,
            });
            expect(paused['mode'], 'paused');
            if (mode != 'daily-life') {
              final self = mode == 'self-reminder';
              final promise = self ? '我答应今晚替你选照片' : '记得带面试材料\n备注「正本和"复印件"」';
              final seeded = await Process.run(exe, [
                '--input-type=module',
                '-e',
                "import {DatabaseSync} from 'node:sqlite'; const db=new DatabaseSync(process.argv[1]); "
                "const at=Date.parse('2026-12-08T05:00:00Z'); "
                // A reminder is visible only while its matching fact is available to this role.
                "db.prepare('insert into memory_fact (id,owner_key,kind,category,channel,subject,text,created_at,last_seen_at) "
                "values (?, ?, ?, ?, ?, ?, ?, ?, ?)').run('fact','oh-jingjing','fact','promise','fact',process.argv[2],process.argv[3],at-120000,at-120000); "
                "db.prepare('insert into memory_promise (id,owner_key,fact_id,party,text,due_at,remind_at,grace_until,state,created_at,settled_at,reminded_at,time_word) "
                "values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)').run('test-promise','oh-jingjing','fact',process.argv[2],process.argv[3],at+60000,at-60000,at+120000,'open',at-120000,0,0,'今天');",
                '${home.path}/.ondra/user/ondra.db',
                self ? 'self' : 'user',
                promise,
              ]);
              expect(seeded.exitCode, 0, reason: seeded.stderr.toString());
              if (mode == 'settled-while-drafting') {
                await drafting.future.timeout(const Duration(seconds: 15));
                final closed = await Process.run(exe, [
                  '--input-type=module', '-e',
                  "import {DatabaseSync} from 'node:sqlite'; const db=new DatabaseSync(process.argv[1]); "
                  "db.prepare(\"UPDATE memory_promise SET state='kept' WHERE id='test-promise'\").run();",
                  '${home.path}/.ondra/user/ondra.db',
                ]);
                expect(closed.exitCode, 0, reason: closed.stderr.toString());
                release.complete();
                await Future<void>.delayed(const Duration(seconds: 3));
                expect(requests, hasLength(1));
                expect(client!.messages, isEmpty);
                expect((await history.load()).records, isEmpty);
                evidence = true;
                return;
              }
              await until(() => client!.messages.isNotEmpty);
              expect(client!.messages.single.text, self ? '把候选的几张发我吧。' : '面试材料记得带。');
              expect(requests, hasLength(1));
              final reminder = systemText(requests.single);
              expect(reminder, contains(sceneCue));
              expect(reminder.indexOf(openingCue), greaterThan(reminder.indexOf(sceneCue)));
              expect(reminder, contains(self ? '这是你自己答应的事' : '提醒时说清惦记的具体事项'));
              final record = requests.single
                  .where((m) => m['role'] == 'user')
                  .map((m) => m['content'].toString())
                  .singleWhere((s) => s.startsWith('约定记录\n'));
              final material = jsonDecode(record.split('\n').last) as Map;
              expect(material['约定状态'], contains(self ? '你答应用户的事' : '用户答应的事'));
              expect(material['当时原话'], promise);
              expect(offeredTools.single, isEmpty);
              expect(reminder, isNot(contains(shareCue)));
              expect(reminder, isNot(contains(chatCue)));
              final current = await client!.dailyLife({'action': 'view'});
              expect(current['experiences'], isEmpty);
              evidence = true;
              return;
            }
            expect(await client!.send('我到家了'), SendOutcome.sent);
            final diary = await client!.dailyLife({'action': 'view'});
            expect((diary['chats'] as List).map((entry) => entry['text']), ['我到家了', '到家就好。']);
            expect(requests, hasLength(1));
          } else if (['empty', 'stranger', 'quiet', 'cooling'].contains(mode)) {
            await Future<void>.delayed(const Duration(seconds: 3));
            expect(
              File('${home.path}/.ondra/sessions/desktop/role-oh-jingjing/current.txt.inbox')
                  .existsSync(),
              isTrue,
            );
            expect(requests, isEmpty);
            expect(client!.messages, isEmpty);
          } else if (mode == 'failure' || mode == 'skip') {
            await drafting.future.timeout(const Duration(seconds: 15));
            await Future<void>.delayed(const Duration(seconds: 4));
            expect(requests, hasLength(1));
            expect(client!.messages, isEmpty);
            expect((await history.load()).records, isEmpty);
            if (mode == 'skip') {
              expect(systemText(requests.single), contains(shareCue));
              expect(systemText(requests.single), contains('都不合适就选 skip'));
              final selection = requests.single
                  .where((m) => m['role'] == 'user')
                  .map((m) => m['content'].toString())
                  .singleWhere((content) => content.contains('所选记录的编号'));
              expect(selection, contains('{"action":"skip"}'));
              expect(selection, contains('蓝色车票'));
              await transport!.close();
              client!.dispose();
              await open();
              await Future<void>.delayed(const Duration(seconds: 2));
              expect(requests, hasLength(1));
              await client!.newConversation();
              await Future<void>.delayed(const Duration(seconds: 2));
              expect(requests, hasLength(1));
            }
          } else if (mode == 'damaged-life-on-resume') {
            await until(() => client!.messages.length == 3);
            expect(requests, hasLength(1));
            final session = transport!.sessionId;
            await transport!.close();
            client!.dispose();
            final life = Directory('${home.path}/.ondra/user')
                .listSync()
                .whereType<File>()
                .singleWhere((file) => RegExp(r'daily-life-[\da-f]{24}\.json$').hasMatch(file.path));
            await life.writeAsString('{');
            await open();
            expect(transport!.sessionId, session);
            expect(await client!.send('我答应你今天13:01把面试材料发给你'), SendOutcome.sent);
            expect(client!.messages.last.text, '好，等你发。');
            expect(jsonEncode(offeredTools.last), isNot(contains('record_life_change')));
            await File('${home.path}/.ondra/fixture-minutes').writeAsString('2');
            await until(() => client!.messages.last.text == '对了，面试材料现在方便发吗？');
            expect(requests, hasLength(3));
            expect(systemText(requests.last), contains('提醒时说清惦记的具体事项'));
            expect((await history.load()).records.where((r) => r.deliveryId != null), hasLength(2));
            expect(life.readAsStringSync(), '{');
          } else if (mode == 'delivery-retry') {
            await drafting.future.timeout(const Duration(seconds: 15));
            await Future<void>.delayed(const Duration(seconds: 3));
            expect(client!.messages, isEmpty);
            expect((await history.load()).records, isEmpty);
            await failedWrite.delete();
            await until(() => client!.messages.length == 3);
            expect(requests, hasLength(1));
            expect((await history.load()).records, hasLength(1));
            final diary = await client!.dailyLife({'action': 'view'});
            expect(diary['chats'], hasLength(1));
          } else if (mode.startsWith('interrupt')) {
            await drafting.future.timeout(const Duration(seconds: 15));
            final waiting = mode.endsWith('-brief');
            final human = client!.send(
              '我到家了',
              wait: waiting ? ReplyWait.brief : ReplyWait.immediate,
            );
            await Future<void>.delayed(const Duration(milliseconds: 300));
            release.complete();
            if (waiting) {
              await Future<void>.delayed(const Duration(milliseconds: 650));
              expect(await client!.send('有件事想和你说'), SendOutcome.queued);
            }
            expect(await human, SendOutcome.sent);
            expect(client!.messages.map((m) => m.text), [
              '我到家了', if (waiting) '有件事想和你说', '到家就好。',
            ]);
            if (waiting) expect(jsonEncode(requests.last), contains('有件事想和你说'));
            expect(requests, hasLength(2));
            expect(systemText(requests.last), isNot(contains(openingCue)));
            expect(systemText(requests.last), isNot(contains(replyCue)));
            expect(systemText(requests.last), contains(chatCue));
            expect(jsonEncode(requests.last), isNot(contains(shareCue)));
            expect(offeredTools.first, isEmpty);
            expect(offeredTools.last, isNotEmpty);
            expect(
              (await history.load()).records.where((r) => r.deliveryId != null),
              isEmpty,
            );
          } else {
            await until(() => client!.messages.length >= 3);
            expect(requests, hasLength(1));
            expect(
              client!.messages.map((m) => m.role),
              everyElement(ChatRole.assistant),
            );
            expect(client!.messages.map((m) => m.text), [first, second, third]);
            expect(systemText(requests.first), contains(openingCue));
            expect(systemText(requests.first), contains(shareCue));
            expect(systemText(requests.first), isNot(contains(chatCue)));
            final input = jsonEncode(requests.first);
            expect(input, contains('蓝色车票'));
            expect(input, contains('翻过旧硬件的资料'));
            expect(input, isNot(contains('local-ticket')));
            expect(input, isNot(contains('local-hardware')));
            expect(input, isNot(contains('明天准备还书')));
            expect(input.contains('minutesAgo'), mode == 'change-topic');
            expect(input.contains('2026-12-08 13:00'), mode == 'change-topic');
            expect(systemText(requests.first), isNot(contains(replyCue)));
            expect(offeredTools.first, isEmpty);
            if (mode == 'change-topic') {
              expect(await client!.send('我到家了'), SendOutcome.sent);
              expect(client!.messages.last.text, '到家就好。');
              expect(requests, hasLength(2));
              expect(systemText(requests.last), contains(replyCue));
              expect(systemText(requests.last), contains('对方换了话题'));
              expect(jsonEncode(requests.last), isNot(contains(shareCue)));
              expect(systemText(requests.last), isNot(contains(chatCue)));
              expect(systemText(requests.last), isNot(contains(openingCue)));
              evidence = true;
              return;
            }
            final firstId = transport!.sessionId;
            await until(() => File(history.path).existsSync());
            final receipt = (await history.load()).records.single.deliveryId;
            expect(receipt, isNotNull);
            final cooldown = File('${home.path}/.ondra/user/proactive-reason.json').readAsStringSync();
            expect(cooldown, contains(':local-ticket'));
            expect(cooldown, isNot(contains(':local-hardware')));
            expect(systemText(requests.first), contains('【相处分寸】'));
            expect(input, isNot(contains('你们现在是')));
            expect(input, isNot(contains('stageLabel')));
            final daily = await Process.run(exe, [
              '--input-type=module',
              '-e',
              "import {DatabaseSync} from 'node:sqlite'; console.log(JSON.stringify(new DatabaseSync(process.argv[1]).prepare('select proactive_used, trust_gain from relationship_daily').get()));",
              '${home.path}/.ondra/user/ondra.db',
            ]);
            expect(jsonDecode(daily.stdout as String), {
              'proactive_used': 1,
              'trust_gain': 0,
            });
            await transport!.close();
            client!.dispose();
            await open();
            expect(transport!.sessionId, firstId);
            await Future<void>.delayed(const Duration(seconds: 2));
            expect(requests, hasLength(1));
            expect(client!.messages.map((m) => m.text), [first, second, third]);
            expect(await client!.send('后来呢'), SendOutcome.sent);
            expect(client!.messages.map((m) => m.text).last, continuation);
            expect(requests, hasLength(2));
            expect(systemText(requests.last), contains(replyCue));
            expect(systemText(requests.last).indexOf(replyCue),
                greaterThan(systemText(requests.last).indexOf(sceneCue)));
            expect(jsonEncode(requests.last), isNot(contains(shareCue)));
            expect(jsonEncode(requests.last), isNot(contains('所选记录的编号')));
            expect(systemText(requests.last), isNot(contains(chatCue)));
            for (final request in requests) {
              final system = systemText(request);
              expect(sceneCue.allMatches(system), hasLength(1));
              expect(system, isNot(contains('点开对方的私聊框')));
              expect('【角色 Skill】'.allMatches(system), hasLength(1));
              expect(system, isNot(contains('helpful software engineer assistant')));
              expect(system, isNot(contains('powered by DeepSeek Harness')));
            }
            expect(jsonEncode(requests.last), isNot(contains('local-hardware')));
            expect(jsonEncode(requests.last), isNot(contains('明天准备还书')));
            expect(jsonEncode(requests.last), isNot(contains('disclosures')));
            expect(systemText(requests.last), isNot(contains(openingCue)));
            expect(offeredTools.last, isNotEmpty);
            expect(
              requests.last
                  .where((m) => m['role'] == 'assistant')
                  .map((m) => m['content'].toString())
                  .join(),
              contains('$first$second\n$third'),
            );
            expect(
              (await history.load()).records.where((r) => r.deliveryId != null),
              hasLength(1),
            );
            expect(await client!.send('我到家了'), SendOutcome.sent);
            expect(client!.messages.last.text, '到家就好。');
            expect(requests, hasLength(3));
            for (final request in requests) {
              expect('【相处分寸】'.allMatches(jsonEncode(request)), hasLength(1));
            }
            final relation = await Process.run(exe, [
              '--input-type=module',
              '-e',
              "import {DatabaseSync} from 'node:sqlite'; "
              "const db = new DatabaseSync(process.argv[1], {readOnly: true}); "
              "console.log(JSON.stringify(db.prepare('select persona_id, stage, interactions, known_days, contact_days, trust, affection, intimacy, segment_units, segment_active_ms from relationship').all()));",
              '${home.path}/.ondra/user/ondra.db',
            ]);
            expect(relation.exitCode, 0, reason: relation.stderr.toString());
            final row = (jsonDecode(relation.stdout as String) as List).single;
            expect(row['persona_id'], 'oh-jingjing');
            expect(row['interactions'], 2);
            expect(row['stage'], 2);
            // Only the user's 后来呢 and 我到家了 contribute. The proactive
            // opener, history restore, and long model replies add no volume.
            expect(row['segment_units'], 7);
            expect(row['segment_active_ms'], inInclusiveRange(0, 60000));
            // The fixture last spoke yesterday. Credit today's return once for the two replies.
            expect(row['known_days'], 13);
            expect(row['contact_days'], 1);
            expect(row['trust'], closeTo(0.30 + 0.0045 * (1 + 1 / 31), 0.0001));
            expect(row['affection'], closeTo(0.1186, 0.0001));
            expect(row['intimacy'], inInclusiveRange(0.0026, 0.0081));
            expect(systemText(requests.last), isNot(contains(replyCue)));
            expect(systemText(requests.last), isNot(contains(openingCue)));
            expect(chatCue.allMatches(jsonEncode(requests.last)), hasLength(1));
            expect(jsonEncode(requests.last), isNot(contains(shareCue)));
            // Simulate the UI closing before its append; the durable kernel receipt fills the gap.
            await transport!.close();
            client!.dispose();
            await history.clear();
            await open();
            await until(() => client!.messages.length == 3);
            expect(client!.messages.map((m) => m.text), [first, second, third]);
            expect((await history.load()).records.single.deliveryId, receipt);
            await client!.newConversation();
            final nextId = transport!.sessionId;
            expect(nextId, isNot(firstId));
            await transport!.close();
            client!.dispose();
            await open();
            expect(transport!.sessionId, nextId);
            expect(client!.messages, isEmpty);
            expect(await client!.send('我到家了'), SendOutcome.sent);
            expect(requests, hasLength(4));
            expect(jsonEncode(requests.last), isNot(contains(replyCue)));
            expect(jsonEncode(requests.last), isNot(contains(openingCue)));
          }
          evidence = true;
        } finally {
          if (!release.isCompleted) release.complete();
          await transport?.close();
          client?.dispose();
          await model.close(force: true);
          if (evidence) {
            await home.delete(recursive: true);
          } else {
            stderr.writeln('Isolated diagnostic directory: ${home.path}');
          }
        }
      },
      skip: runtime == null
          ? 'Set ONDRA_TEST_RUNTIME to the bundled desktop runtime directory'
          : false,
    );
  }
}

Future<void> until(bool Function() check) async {
  final limit = DateTime.now().add(const Duration(seconds: 18));
  while (!check()) {
    if (DateTime.now().isAfter(limit)) {
      throw TimeoutException('desktop delivery');
    }
    await Future<void>.delayed(const Duration(milliseconds: 60));
  }
}
