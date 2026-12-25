import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/app/notifier.dart';
import 'package:ondra/app/prefs.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_stub.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/reply_window.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/prompt_blocks_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-developer/ui/inspection.dart';

class _Chat extends UnavailableTransport
    implements BatchTransport, ChatBubbleTiming {
  final sent = <List<SendDraft>>[];
  final replies = <StreamController<List<String>>>[];
  @override
  bool get isConnected => true;
  @override
  Duration get gapBeforeBubble => const Duration(milliseconds: 70);

  @override
  Stream<ChatChunk> sendBatch(
    List<SendDraft> messages, {
    InspectedTurn? inspection,
    bool confirmBubbles = false,
  }) {
    sent.add(messages);
    final response = StreamController<List<String>>();
    replies.add(response);
    return response.stream.expand(ChatChunkSequence().split);
  }

  void answer(List<String> blocks) {
    replies.last.add(blocks);
    unawaited(replies.last.close());
  }

  @override
  void stop() {
    final active = replies.lastOrNull;
    if (active != null && !active.isClosed) unawaited(active.close());
  }
}

void main() {
  late Directory home;
  setUp(() {
    home = Directory.systemTemp.createTempSync('chat-cadence-');
    setPrefHome(home.path);
    Notifier.probe = NotifierProbe();
  });
  tearDown(() {
    Notifier.probe = null;
    setPrefHome(null);
    home.deleteSync(recursive: true);
  });

  ChatClient open(_Chat chat, [MemoryChatHistoryStore? history]) {
    final client = ChatClient(
      transport: chat,
      history: history ?? MemoryChatHistoryStore(),
    );
    addTearDown(client.dispose);
    return client;
  }

  testWidgets('五个角色交错连发，单独停止、换会话和连续打字互不干扰', (tester) async {
    final transports = List.generate(5, (_) => _Chat());
    final clients = transports.map((chat) => open(chat)).toList();
    final results = [
      for (final (i, client) in clients.indexed)
        client.send(
          '第$i 人',
          wait: i == 4 ? ReplyWait.patient : ReplyWait.brief,
        ),
    ];
    await tester.pump(const Duration(seconds: 1));
    for (final (i, client) in clients.indexed) {
      await client.send('补充$i', wait: ReplyWait.brief);
    }
    clients[0].stop();
    await clients[1].newConversation();
    for (var second = 2; second <= 15; second++) {
      clients[2].typing();
      clients[4].typing();
      await tester.pump(const Duration(seconds: 1));
      for (final (index, at) in [(3, 3), (2, 10), (4, 15)]) {
        final chat = transports[index];
        if (second < at) expect(chat.sent, isEmpty);
        if (second == at) {
          expect(chat.sent.single.map((m) => m.text), [
            '第$index 人',
            '补充$index',
          ]);
          chat.answer(['回答$index']);
          await tester.pump();
        }
      }
    }
    expect(transports.take(2).every((chat) => chat.sent.isEmpty), isTrue);
    expect(await Future.wait(results), [
      SendOutcome.stopped,
      SendOutcome.stopped,
      SendOutcome.sent,
      SendOutcome.sent,
      SendOutcome.sent,
    ]);
    for (final (i, client) in clients.indexed.skip(2)) {
      expect(client.messages.map((m) => m.text), ['第$i 人', '补充$i', '回答$i']);
    }
  });

  testWidgets('补充内容的等待与上轮回复同时进行，首批不重发，不重复等待', (tester) async {
    final chat = _Chat();
    final client = open(chat);
    final first = client.send('先聊一件事');
    await client.send('还有', wait: ReplyWait.brief);
    await tester.pump(const Duration(seconds: 1));
    await client.send('第二件事', wait: ReplyWait.brief);
    await tester.pump(const Duration(seconds: 3));
    expect(chat.sent, hasLength(1));
    chat.answer(['好呀']);
    await tester.pump();
    expect(chat.sent.map((batch) => batch.map((m) => m.text)), [
      ['先聊一件事'],
      ['还有', '第二件事'],
    ]);
    chat.answer(['一起接上']);
    await tester.pump();
    expect(await first, SendOutcome.sent);
    expect(client.messages.map((m) => m.text), [
      '先聊一件事',
      '还有',
      '第二件事',
      '好呀',
      '一起接上',
    ]);
  });

  testWidgets('上一轮将结束时再打字会继续等，过期计时器不能带走新会话', (tester) async {
    final chat = _Chat();
    final client = open(chat);
    final first = client.send('甲');
    await client.send('乙', wait: ReplyWait.brief);
    await tester.pump(const Duration(seconds: 3));
    client.typing();
    chat.answer(['甲的回复']);
    await tester.pump(const Duration(seconds: 1));
    expect(chat.sent, hasLength(1));
    await client.newConversation();
    final fresh = client.send('新消息', wait: ReplyWait.patient);
    await tester.pump(const Duration(seconds: 4));
    expect(chat.sent, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    expect(chat.sent.last.single.text, '新消息');
    chat.answer(['新的回复']);
    await tester.pump();
    expect(await fresh, SendOutcome.sent);
    expect(await first, SendOutcome.stopped);
    expect(client.messages.map((m) => m.text), ['新消息', '新的回复']);
  });

  test('三条回复之间补发并手动停止，重读文件只还原实际看到的内容', () async {
    final chat = _Chat();
    final path = '${home.path}/history.jsonl';
    final history = JsonlChatHistoryStore(path: path);
    final client = ChatClient(transport: chat, history: history);
    addTearDown(client.dispose);
    final first = client.send('你在哪');
    chat.answer(['到啦。', '你在哪？', '我在车站门口。']);
    await Future<void>.delayed(Duration.zero);
    expect(client.messages.last.text, '到啦。');
    client.attach(
      const ChatAttachment(path: '/private/file.png', name: 'file.png'),
    );
    await client.send('我在这里', wait: ReplyWait.brief);
    client.stop();
    expect(
      await first.timeout(const Duration(seconds: 2)),
      SendOutcome.stopped,
    );
    await client.lastPersist;
    expect(chat.sent, hasLength(1));
    final original = client.messages.map((m) => m.text).toList();
    expect(original, ['你在哪', '到啦。', '我在这里\n[附件] file.png']);
    expect(client.messages.every((m) => !m.streaming), isTrue);
    final newTransport = _Chat();
    final reopened = ChatClient(
      transport: newTransport,
      history: JsonlChatHistoryStore(path: path),
    );
    addTearDown(reopened.dispose);
    await reopened.restoreHistory();
    expect(reopened.messages.take(3).map((m) => m.text), original);
    expect(reopened.messages.last.text, contains('未自动重发'));
    expect(newTransport.sent, isEmpty);
    expect(File(path).readAsStringSync(), isNot(contains('/private')));
  });

  testWidgets('一条已显示后用户补发，后两条照常到达，重开顺序一致', (tester) async {
    final history = MemoryChatHistoryStore();
    final chat = _Chat();
    final client = open(chat, history);
    final first = client.send('出发');
    chat.answer(['甲', '乙', '丙']);
    await tester.pump();
    await client.send('补充 1');
    await client.send('补充 2');
    await tester.pump(const Duration(milliseconds: 70));
    expect(chat.sent, hasLength(1));
    await tester.pump(const Duration(milliseconds: 70));
    expect(chat.sent, hasLength(2));
    chat.answer(['一起回答']);
    await tester.pump();
    expect(await first, SendOutcome.sent);
    final rows = (await history.load()).records;
    expect(rows.map((row) => row.text), [
      '出发',
      '甲',
      '补充 1',
      '补充 2',
      '乙',
      '丙',
      '一起回答',
    ]);
    expect(rows.map((row) => row.batchId).toSet(), hasLength(2));
    expect(rows[2].at, chat.sent[1].first.sentAt);
    final reopened = open(_Chat(), history);
    await reopened.restoreHistory();
    expect(reopened.messages.map((m) => m.text), rows.map((row) => row.text));
  });

  test('混发文字和图片逐条组装，远程避免私有字段，坏附件不发残缺请求', () async {
    final files = [
      for (final n in [1, 2])
        File('${home.path}/$n.png')..writeAsBytesSync([n]),
    ];
    final messages = [
      for (final (i, file) in files.indexed)
        SendDraft(
          text: i == 0 ? '昨天' : '',
          sentAt: i + 10,
          attachments: [ChatAttachment.fromPath(file.path)],
        ),
    ];
    final blocks = await promptBlocks(
      messages,
      local: true,
      stopped: () => false,
    );
    expect(blocks.map((block) => block['type']), [
      'text',
      'image',
      'text',
      'image',
    ]);
    expect(blocks.map((block) => block['ondraSentAt']), [10, null, 11, null]);
    expect(blocks[1]['name'], '1.png');
    expect(blocks[3]['name'], '2.png');
    final remote = await promptBlocks(
      [const SendDraft(text: '第一张', attachments: []), ...messages],
      local: false,
      stopped: () => false,
    );
    expect(remote.take(2).map((b) => b['text']).join(), '第一张\n昨天');
    expect(remote[2]['type'], 'image');
    expect(
      remote.any(
        (block) =>
            block.containsKey('ondraSentAt') || block.containsKey('name'),
      ),
      isFalse,
    );
    files.last.deleteSync();
    await expectLater(
      promptBlocks(messages, local: true, stopped: () => false),
      throwsStateError,
    );
  });
}
