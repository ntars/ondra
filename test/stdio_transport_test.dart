import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/app/data_maintenance.dart';
import 'package:ondra/app/kernel_status.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_stub.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/reply_window.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/stdio_transport_io.dart';

void main() {
  late String node;
  late _Fixture fixture;

  setUpAll(() async {
    final result = await Process.run('node', ['-p', 'process.execPath'], stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '协议 fixture 需要本机 Node.js');
    node = (result.stdout as String).trim();
  });

  setUp(() async {
    fixture = _Fixture(
      await Directory.systemTemp.createTemp('ondra-stdio-'),
      node,
    );
  });

  tearDown(() => fixture.dispose());

  test('安卓状态广播复用现有连接，只发一次批量通知，断开后取消旧通知', () async {
    final events = KernelStatus();
    addTearDown(events.dispose);
    final transport = fixture.transport(scenario: 'status-events', statusEvents: events);
    await transport.connect();
    expect(events.available, isTrue);
    final before = (events.memory, events.emotion, events.relationship);
    final received = Completer<void>();
    var batches = 0;
    events.addListener(() {
      batches++;
      if (!received.isCompleted) received.complete();
    });
    await transport.warmupModel();
    await received.future.timeout(const Duration(seconds: 3));
    expect(batches, 1);
    expect((events.memory, events.emotion, events.relationship),
        (before.$1 + 1, before.$2 + 1, before.$3 + 1));
    expect(fixture.requests('initialize'), hasLength(1));
    expect(fixture.requests('session/prompt'), isEmpty);
    await transport.close();
    expect(events.available, isFalse);
    final stopped = events.memory;
    events.receive(['memory']);
    expect(events.memory, stopped);
    await transport.connect();
    expect(events.available, isTrue);
    expect(events.memory, greaterThan(stopped));
    await transport.close();
  });

  test('安卓内核空闲退出通知聊天和状态页，恢复连接和正常停机不误报', () async {
    final events = KernelStatus();
    addTearDown(events.dispose);
    final client = ChatClient(history: MemoryChatHistoryStore());
    addTearDown(client.dispose);
    var disconnects = 0;
    final transport = fixture.transport(
      scenario: 'status-events',
      statusEvents: events,
      onDisconnected: (source, reason) {
        disconnects++;
        client.onTransportDisconnected(source, reason);
      },
    );
    client.useTransport(transport);
    await client.connect();
    expect(client.connected, isTrue);
    expect(events.available, isTrue);
    // 直接通过传输层结束一轮，退出时 ChatClient 没有挂起的请求。
    await transport.send('exit-idle').drain<void>();
    await fixture.waitFor(() => !client.connected);
    expect(client.offlineReason, contains('exit 21'));
    expect(events.available, isFalse);
    expect(fixture.requests('initialize'), hasLength(1));
    await client.connect();
    expect(client.connected, isTrue);
    expect(client.offlineReason, isNull);
    expect(events.available, isTrue);
    client.onTransportDisconnected(transport, 'late close');
    expect(client.connected, isTrue);
    await client.pauseKernel();
    await client.closeTransport();
    expect(disconnects, 1);
    expect(client.offlineReason, isNull);
    expect(events.available, isFalse);
  });

  test('旧内核没有广播能力也能连接和使用原有请求', () async {
    final events = KernelStatus();
    addTearDown(events.dispose);
    final transport = fixture.transport(statusEvents: events);
    await transport.connect();
    expect(events.available, isFalse);
    await transport.warmupModel();
    await transport.close();
  });

  Matcher stateError(String message) => isA<StateError>().having(
    (error) => error.message,
    'message',
    contains(message),
  );

  String realPath(String path) =>
      Directory(path).resolveSymbolicLinksSync().replaceFirst(
        RegExp(r'^/private(?=/var/)'),
        '',
      );

  test('重连读取消息间隔，关闭夜间放慢时不受本机时钟影响', () async {
    final dshHome = '${fixture.home.path}/timing';
    final transport = fixture.transport(dshHome: dshHome);
    final patch = File('$dshHome/profiles/ondra/cordis.patch.yml');
    for (final (speed, ms) in [(12, 150), (6, 300), (3, 600), (8, 225)]) {
      patch.writeAsStringSync('''
- insert:
    - id: ondra-rhythm
      name: '@ondra/cordis-plugin-ondra-rhythm'
      config:
        charsPerSecond: $speed
        nightEnabled: false
''');
      await transport.connect();
      expect(transport.gapBeforeBubble.inMilliseconds, ms);
      await transport.close();
    }
  });

  test('桌面内核的多步回复按正文块逐条显示，重开保持同样的气泡', () async {
    final history = MemoryChatHistoryStore();
    final client = ChatClient(transport: fixture.transport(), history: history);
    final counts = <int>{};
    List<String> replies(ChatClient c) => [
      for (final m in c.messages)
        if (m.role == ChatRole.assistant && m.text.isNotEmpty) m.text,
    ];
    client.addListener(() => counts.add(replies(client).length));
    expect(await client.send('chat-bubbles'), SendOutcome.sent,
        reason: [client.offlineReason, ...client.messages.map((m) => m.text)].join(' '));
    const expected = ['先看看。', '找到了。', '就在窗台上。'];
    expect(replies(client), expected);
    expect(counts, containsAllInOrder([1, 2, 3]));
    await client.lastPersist;
    final reopened = ChatClient(history: history);
    await reopened.restoreHistory();
    expect(replies(reopened), expected);
    reopened.dispose();
    await client.closeTransport();
    client.dispose();
  });

  group('新收发消息的内核编号关联', () {
    Directory tempDir() {
      final dir = Directory.systemTemp.createTempSync('ondra-links-');
      addTearDown(() => dir.deleteSync(recursive: true));
      return dir;
    }

    test('收发消息领到内核原生编号，跨重开可查，旁挂不含正文', () async {
      final path = '${tempDir().path}/role-a/history.jsonl';
      final history = JsonlChatHistoryStore(path: path);
      final client = ChatClient(transport: fixture.transport(), history: history);
      addTearDown(client.dispose);
      expect(await client.send('你好'), SendOutcome.sent,
          reason: client.offlineReason);
      await client.lastPersist;
      final session = client.sessionId!;
      final records = (await history.load()).records;
      final user = records.singleWhere((r) => r.role == 'user');
      final assistant = records.singleWhere((r) => r.role == 'assistant');
      final links = (await history.loadKernelLinks()).links;
      final userLink = resolveKernelLink(links, records,
          sessionId: session, role: 'user', localId: user.localId!, part: 0);
      expect(userLink, isNotNull);
      expect(userLink!.kind, 'prompt');
      expect(userLink.kernelId, startsWith('msg-'));
      final assistantLink = resolveKernelLink(links, records,
          sessionId: session, role: 'assistant', localId: assistant.localId!,
          part: 0);
      expect(assistantLink, isNotNull);
      expect(assistantLink!.kind, 'message');
      expect(assistantLink.kernelId, startsWith('amsg-'));
      // 用户回执编号与助手事件编号是两套原生编号，不能混用。
      expect(assistantLink.kernelId, isNot(userLink.kernelId));
      // 旁挂与历史同目录，随该角色的历史一起备份、迁移与恢复。
      final sidecar = File(path.replaceFirst(RegExp(r'\.jsonl$'), '.links.jsonl'));
      expect(sidecar.existsSync(), isTrue);
      expect(sidecar.parent.path, File(path).parent.path);
      // 旁挂只有编号与定位字段，不含任何正文。
      expect(sidecar.readAsStringSync().contains('你好'), isFalse);
      // 重开：新存储实例仍能解析出同一个编号。
      final reopened = JsonlChatHistoryStore(path: path);
      final reopenedLinks = (await reopened.loadKernelLinks()).links;
      expect(
        resolveKernelLink(reopenedLinks, records,
            sessionId: session, role: 'user', localId: user.localId!, part: 0)!
            .kernelId,
        userLink.kernelId,
      );
    });

    test('同样的文字发两次也各领一个编号，不按正文取首条', () async {
      final path = '${tempDir().path}/role-a/history.jsonl';
      final history = JsonlChatHistoryStore(path: path);
      final client = ChatClient(transport: fixture.transport(), history: history);
      addTearDown(client.dispose);
      await client.send('早');
      await client.lastPersist;
      await client.send('早');
      await client.lastPersist;
      final session = client.sessionId!;
      final records = (await history.load()).records;
      final users = records.where((r) => r.role == 'user').toList();
      expect(users, hasLength(2));
      expect(users[0].text, users[1].text, reason: '正文逐字相同');
      final links = (await history.loadKernelLinks()).links;
      final ids = [
        for (final user in users)
          resolveKernelLink(links, records,
              sessionId: session, role: 'user', localId: user.localId!,
              part: 0)!
              .kernelId,
      ];
      expect(ids.toSet(), hasLength(2),
          reason: '同一句话是两次真实表达，编号必须各不同');
    });

    test('连发合并成一次请求：一个用户编号对多条本地记录', () async {
      final path = '${tempDir().path}/role-a/history.jsonl';
      final history = JsonlChatHistoryStore(path: path);
      final client = ChatClient(transport: fixture.transport(), history: history);
      addTearDown(client.dispose);
      final first = client.send('甲', wait: ReplyWait.brief);
      final second = client.send('乙', wait: ReplyWait.brief);
      await Future.wait([first, second]);
      await client.lastPersist;
      expect(fixture.requests('session/prompt'), hasLength(1), reason: '一次请求');
      final session = client.sessionId!;
      final records = (await history.load()).records;
      final users = records.where((r) => r.role == 'user').toList();
      expect(users, hasLength(2));
      expect(users.map((u) => u.batchId).toSet(), hasLength(1), reason: '同一批');
      final links = (await history.loadKernelLinks()).links;
      final ids = {
        for (final user in users)
          resolveKernelLink(links, records,
              sessionId: session, role: 'user', localId: user.localId!,
              part: 0)!
              .kernelId,
      };
      // 一次请求只回一个用户编号，却要落到这一批的**每一条**本地记录上。
      expect(ids, hasLength(1));
      expect(ids.single, startsWith('msg-'));
      // 只按 localId 取首条会漏掉第二条；两条分别都能命中同一编号。
      expect(
        kernelLinksFor(links,
            sessionId: session, role: 'user', localId: users[1].localId!),
        hasLength(1),
      );
    });

    test('分条回复的助手编号按正文分段落到对应气泡', () async {
      final history = MemoryChatHistoryStore();
      final client = ChatClient(transport: fixture.transport(), history: history);
      addTearDown(client.dispose);
      expect(await client.send('chat-bubbles'), SendOutcome.sent,
          reason: client.offlineReason);
      await client.lastPersist;
      final session = client.sessionId!;
      final records = (await history.load()).records;
      final bubbles = records.where((r) => r.role == 'assistant').toList();
      expect(bubbles.map((b) => b.text), ['先看看。', '找到了。', '就在窗台上。']);
      final links = (await history.loadKernelLinks()).links;
      final first = uniqueKernelLink(links,
          sessionId: session, role: 'assistant', localId: bubbles[0].localId!,
          part: 0);
      final second = uniqueKernelLink(links,
          sessionId: session, role: 'assistant', localId: bubbles[1].localId!,
          part: 0);
      final third = uniqueKernelLink(links,
          sessionId: session, role: 'assistant', localId: bubbles[2].localId!,
          part: 1);
      expect(first, isNotNull);
      expect(second, isNotNull);
      expect(third, isNotNull);
      expect(first!.kernelId, startsWith('amsg-'));
      // 第 2、3 条气泡来自同一条内核消息的不同正文分段。
      expect(second!.kernelId, third!.kernelId);
      expect(second.kernelId, isNot(first.kernelId));
      // 分段不能无视：第 2 条气泡只认分段 0。
      expect(
        uniqueKernelLink(links,
            sessionId: session,
            role: 'assistant',
            localId: bubbles[1].localId!,
            part: 1),
        isNull,
      );
    });

    test('内核不给助手编号时只写用户关联，缺证不猜', () async {
      final history = MemoryChatHistoryStore();
      final client = ChatClient(
        transport: fixture.transport(scenario: 'no-message-id'),
        history: history,
      );
      addTearDown(client.dispose);
      await client.send('好');
      await client.lastPersist;
      final links = (await history.loadKernelLinks()).links;
      expect(links.where((l) => l.role == 'user'), hasLength(1));
      expect(links.where((l) => l.role == 'assistant'), isEmpty);
    });

    test('空白块 + 无编号消息：缺号位置不被挤给邻条，不做整轮等数配对', () async {
      final history = MemoryChatHistoryStore();
      final client = ChatClient(transport: fixture.transport(), history: history);
      addTearDown(client.dispose);
      expect(await client.send('msg69-white-compensate'), SendOutcome.sent,
          reason: client.offlineReason);
      await client.lastPersist;
      final session = client.sessionId!;
      final records = (await history.load()).records;
      final bubbles = records.where((r) => r.role == 'assistant').toList();
      expect(bubbles.map((b) => b.text), ['X1', 'Y1']);
      final links = (await history.loadKernelLinks()).links;
      // 第一条消息（含一个纯空白块）只算一块：X1 领到它的编号，分段 0。
      final x = links.where((l) => l.localId == bubbles[0].localId).toList();
      expect(x.single.kernelId, 'amsg-A');
      expect(x.single.part, 0);
      expect(session, isNotEmpty);
      // 第二条消息没有编号：旁挂里不能有它的行，更不能认成 amsg-A@1。
      expect(links.where((l) => l.localId == bubbles[1].localId), isEmpty);
    });

    test('空白块在编号侧同样被丢弃，真实块仍领到编号', () async {
      final history = MemoryChatHistoryStore();
      final client = ChatClient(transport: fixture.transport(), history: history);
      addTearDown(client.dispose);
      expect(await client.send('msg69-white-solo'), SendOutcome.sent,
          reason: client.offlineReason);
      await client.lastPersist;
      final records = (await history.load()).records;
      final bubbles = records.where((r) => r.role == 'assistant').toList();
      expect(bubbles.map((b) => b.text), ['X1']);
      final links = (await history.loadKernelLinks()).links;
      final assistant = links.where((l) => l.role == 'assistant').toList();
      // 空白块不再让整轮助手编号静默丢失：唯一真实块仍领到编号。
      expect(assistant, hasLength(1));
      expect(assistant.single.kernelId, 'amsg-A');
      expect(assistant.single.part, 0);
      expect(assistant.single.localId, bubbles.single.localId);
    });
  });

  test('按人设隔离归档并接续聊天，首个角色继承旧聊天，只改身份不换会话', () async {
    final transport = fixture.transport(desktopProactive: true);
    final client = ChatClient(transport: transport, history: MemoryChatHistoryStore());
    addTearDown(client.dispose);
    final data = '${fixture.home.path}/.ondra';
    final profile = File('$data/dsh/profiles/ondra/cordis.patch.yml');
    final legacy = File('$data/chat/history.jsonl')..parent.createSync(recursive: true);
    final oldPointer = File('$data/dsh/desktop-session');
    Directory('$data/dsh/sessions').createSync(recursive: true);
    const oldId = 'ondra-101-1';
    oldPointer.writeAsStringSync(oldId);
    File('${fixture.home.path}/sessions.json').writeAsStringSync(jsonEncode({oldId: ['旧约定']}));
    const oldText = '{"role":"user","text":"旧约定","at":1}\n';
    legacy.writeAsStringSync(oldText);
    Future<void> open(String id, {String relation = 'skill'}) async {
      await client.pauseKernel();
      await client.closeTransport();
      profile.writeAsStringSync('''
- insert:
    - id: ondra-persona-loader
      name: '@ondra/cordis-plugin-ondra-persona-loader'
      config:
        activePersona: sample
        active-persona: $id
    - id: ondra-persona-core
      name: '@ondra/cordis-plugin-ondra-persona-core'
      config:
        relation-overrides: '{"$id":{"id":"$relation"}}'
''');
      await client.usePersonaHistory(transport.preparePersona('sample'));
      await client.resumeKernel();
      expect(client.connected, isTrue, reason: client.offlineReason);
    }
    Future<void> say(String text) async {
      expect(await client.send(text), SendOutcome.sent, reason: client.offlineReason);
    }

    const firstArchive = {'personaId': 'role-a', 'action': 'list'};
    expect(await transport.memoryArchive(firstArchive), isNull);
    await open('role-a');
    expect(client.messages.single.text, '旧约定');
    expect(transport.sessionId, oldId);
    final pendingArchive = transport.memoryArchive(firstArchive);
    final reading = transport.working;
    expect((await pendingArchive)?['items'], isEmpty);
    expect(reading, isTrue, reason: '归档读取尚未完成，不能让角色休眠');
    expect(transport.working, isFalse);
    expect(fixture.requests('session/prompt'), isEmpty);
    expect(transport.sessionId, oldId);
    await say('history');
    expect(client.messages.last.text, '旧约定');
    await say('白猫');
    await open('role-b');
    expect(await transport.memoryArchive({
      'personaId': 'role-a', 'action': 'restore', 'confirm': 'restore-archive',
    }), isNull);
    expect(fixture.requests('ondra/memory/archive').single['params'], firstArchive);
    final b = transport.sessionId;
    expect(b, isNot(oldId));
    expect(client.messages, isEmpty);
    await say('渡船');
    await open('role-b', relation: 'elder');
    expect(transport.sessionId, b);
    expect(client.messages.map((m) => m.text), ['渡船', 'reply:渡船']);
    await say('history');
    expect(client.messages.last.text, '渡船');
    await open('role-a');
    expect(transport.sessionId, oldId);
    expect(client.messages.last.text, 'reply:白猫');
    expect(client.messages.any((m) => m.text.contains('渡船')), isFalse);
    await say('history');
    expect(client.messages.last.text, '旧约定|history|白猫');
    await client.newConversation();
    final freshA = transport.sessionId;
    expect(freshA, isNot(oldId));
    await say('新话题');
    await open('role-b');
    expect(transport.sessionId, b);
    expect(client.messages.last.text, '渡船');
    await open('role-a');
    expect(transport.sessionId, freshA);
    expect(client.messages.map((m) => m.text), ['新话题', 'reply:新话题']);
    expect(legacy.readAsStringSync(), oldText);
    expect(oldPointer.readAsStringSync(), oldId);
    await client.closeTransport();
  });

  test('安卓角色未绑定或握手身份不符时不接续会话，重连核实后才允许发送', () async {
    String? owner;
    final transport = fixture.transport(
      scenario: 'persona',
      activePersona: 'hero',
      boundPersonaId: () => owner,
    );
    await expectLater(transport.connect(), throwsA(stateError('未能确认聊天记录')));
    transport.preparePersona('hero');
    await expectLater(transport.connect(), throwsA(stateError('未能确认聊天记录')));
    expect(fixture.requests('initialize'), isEmpty);
    owner = 'hero';
    await expectLater(transport.connect(), throwsA(stateError('未加载当前角色')));
    expect(transport.sessionId, isNull);
    expect(fixture.requests('session/resume'), isEmpty);
    expect(fixture.requests('session/working-directory/get'), isEmpty);
    expect(fixture.requests('session/prompt'), isEmpty);
    await transport.connect();
    expect(await transport.send('确认').toList(), ['reply:确认']);
    expect(fixture.requests('session/prompt'), hasLength(1));
    await transport.close();
  });

  test('手机不开桌面主动消息，关闭进程后仍能续聊和按角色新建', () async {
    Future<StdioDshTransport> open(String persona) async {
      final transport = fixture.transport(activePersona: persona);
      transport.preparePersona(persona);
      expect(transport.chatPersonaId, persona);
      await transport.connect();
      return transport;
    }

    final first = await open('mobile-a');
    final id = first.sessionId;
    expect(id, isNotNull);
    expect(await first.send('青瓷杯').toList(), ['reply:青瓷杯']);
    await first.close();

    final other = await open('mobile-b');
    expect(other.sessionId, isNot(id));
    await other.close();

    final resumed = await open('mobile-a');
    expect(resumed.sessionId, id);
    expect(await resumed.send('history').toList(), ['青瓷杯']);
    resumed.resetSession();
    final nextId = resumed.sessionId;
    expect(nextId, isNot(id));
    expect(await resumed.send('新话题').toList(), ['reply:新话题']);
    await resumed.close();

    final restarted = await open('mobile-a');
    expect(restarted.sessionId, nextId);
    expect(await restarted.send('history').toList(), ['新话题']);
    await restarted.close();
  });

  test('initialize 拒绝后清理进程，重连重新握手且清除旧错误', () async {
    final transport = fixture.transport(scenario: 'reject-initialize-once');
    await expectLater(
      transport.connect(),
      throwsA(stateError('initialize rejected')),
    );
    expect(transport.lastError, contains('initialize rejected'));
    await transport.connect();
    expect(transport.lastError, isNull);
    expect(await transport.send('ok').toList(), ['reply:ok']);
    expect(fixture.requests('initialize'), hasLength(2));
    fixture.expectRetiredBeforeRestart();
  });

  test('并发 connect 共享握手，send 不会在 initialize 完成前发请求', () async {
    final transport = fixture.transport(
      scenario: 'gate-initialize',
      requestTimeout: const Duration(seconds: 20),
      startupTimeout: const Duration(seconds: 20),
    );
    final first = transport.connect();
    final second = transport.connect();
    expect(identical(first, second), isTrue);
    var connected = false;
    final observed = first.then((_) => connected = true);
    final reply = transport.send('concurrent').toList();
    await fixture.waitForRequest('initialize');
    // 握手由测试文件放行，不再依赖固定 120ms 定时器：负载再高，initialize
    // 未放行前 connected 必须仍为 false，且不会提前发 prompt。
    expect(connected, isFalse);
    expect(fixture.requests('session/prompt'), isEmpty);
    File('${fixture.home.path}/release-initialize').writeAsStringSync('go');
    await Future.wait([observed, second]);
    expect(await reply, ['reply:concurrent']);
    expect(fixture.requests('initialize'), hasLength(1));
    expect(
      fixture.records.where((record) => record['event'] == 'start'),
      hasLength(1),
    );
  });

  test('并发 connect 在初始化失败时全部失败，不误报连接成功', () async {
    final transport = fixture.transport(scenario: 'reject-initialize-once');
    final first = transport.connect();
    final second = transport.connect();
    await Future.wait([
      expectLater(first, throwsA(stateError('initialize rejected'))),
      expectLater(second, throwsA(stateError('initialize rejected'))),
    ]);
    await transport.connect();
    expect(fixture.requests('initialize'), hasLength(2));
  });

  test('预热走同一模型入口，无须创建聊天或记入会话用量', () async {
    final transport = fixture.transport();
    final usage = <StepUsage>[];
    final usageSub = transport.usage.listen(usage.add);
    addTearDown(usageSub.cancel);

    expect(await transport.send('usage').toList(), ['reply:usage']);
    final userSession = transport.sessionId;
    expect(userSession, isNotNull);

    await transport.warmupModel();

    final prompts = fixture.requests('session/prompt');
    expect(prompts, hasLength(1));
    expect(fixture.requests('ondra/model/warmup'), hasLength(1));
    expect(transport.sessionId, userSession);
    expect(await transport.send('history').toList(), ['usage']);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    // 第二轮历史回复没有 usage 字段，所以总量必须仍是第一轮，预热
    // 会话即使携带 token 也不能混进当前会话的账。
    expect(usage, hasLength(1));
  });

  test('并发预热共享同一个任务，完成后可再次预热', () async {
    final transport = fixture.transport();
    await Future.wait([
      transport.warmupModel(),
      transport.warmupModel(),
      transport.warmupModel(),
    ]);
    expect(fixture.requests('ondra/model/warmup'), hasLength(1));

    await transport.warmupModel();
    expect(fixture.requests('ondra/model/warmup'), hasLength(2));
  });

  test('预热无正文或内核报错时明确失败，后续真实对话仍可用', () async {
    final empty = fixture.transport(scenario: 'warmup-empty');
    await expectLater(
      empty.warmupModel(),
      throwsA(stateError('模型预热没有返回正文')),
    );
    expect(await empty.send('仍能聊').toList(), ['reply:仍能聊']);
    await empty.close();

    final nextFixture = _Fixture(
      await Directory.systemTemp.createTemp('ondra-stdio-error-'),
      node,
    );
    addTearDown(nextFixture.dispose);
    final failed = nextFixture.transport(scenario: 'warmup-error');
    await expectLater(
      failed.warmupModel(),
      throwsA(stateError('warmup failed')),
    );
    expect(await failed.send('仍能聊').toList(), ['reply:仍能聊']);
  });

  test('同一会话先送达的定时提醒不混入用户这次提问', () async {
    final transport = fixture.transport();
    expect(await transport.send('after-reminder').toList(), ['reply:after-reminder']);
  });

  test('stop 立即结束活动流；下次发送等待旧进程退出并 resume 上下文', () async {
    final transport = fixture.transport(exitDelayMs: 450);
    expect(await transport.send('first').toList(), ['reply:first']);
    final received = Completer<void>();
    final finished = Completer<void>();
    final errors = <Object>[];
    final chunks = <String>[];
    transport
        .send('partial-hang')
        .listen(
          (chunk) {
            chunks.add(chunk);
            received.complete();
          },
          onError: errors.add,
          onDone: finished.complete,
        );
    await received.future.timeout(const Duration(seconds: 3));
    transport.stop();
    final next = transport.send('history').toList();
    await finished.future.timeout(const Duration(seconds: 5));
    expect(chunks, ['partial']);
    expect(errors.single, stateError('已停止'));
    expect(await next, ['first|partial-hang']);
    final prompts = fixture.requests('session/prompt');
    expect(
      prompts.map((request) => (request['params'] as Map)['sessionId']).toSet(),
      hasLength(1),
    );
    expect(fixture.requests('session/resume'), isEmpty);
    expect(fixture.requests('session/query'), isEmpty);
    expect((fixture.requests('session/cancel').single['params'] as Map)['messageId'], 'msg-2');
  });

  test('stop 结清未返回的 prompt 请求，不必等 requestTimeout', () async {
    final transport = fixture.transport(exitDelayMs: 100);
    final pending = expectLater(
      transport.send('hang-prompt').toList(),
      throwsA(stateError('已停止')),
    );
    await fixture.waitForRequest('session/prompt');
    transport.stop();
    final next = transport.send('history').toList();
    await pending.timeout(const Duration(seconds: 5));
    expect(await next, ['hang-prompt']);
    expect(fixture.requests('session/resume'), hasLength(1));
    fixture.expectRetiredBeforeRestart();
  });

  test('初始化中 stop 结清 connect 和 send，下次发送可自动握手', () async {
    final transport = fixture.transport(
      scenario: 'hang-initialize-once',
      requestTimeout: const Duration(seconds: 20),
      startupTimeout: const Duration(seconds: 20),
    );
    final connecting = expectLater(
      transport.connect(),
      throwsA(stateError('已停止')),
    );
    final sending = expectLater(
      transport.send('cancelled').toList(),
      throwsA(stateError('已停止')),
    );
    await fixture.waitForRequest('initialize');
    transport.stop();
    final next = transport.send('next').toList();
    await Future.wait([connecting, sending])
        .timeout(const Duration(seconds: 5));
    expect(await next, ['reply:next']);
    expect(fixture.requests('session/resume'), isEmpty);
    expect(fixture.requests('session/prompt'), hasLength(1));
    fixture.expectRetiredBeforeRestart();
  });

  test('stop 可在 Process.start 前打断且不会残留子进程', () async {
    final transport = fixture.transport();
    final connecting = expectLater(
      transport.connect(),
      throwsA(stateError('已停止')),
    );
    transport.stop();
    final next = transport.send('next').toList();
    await connecting;
    expect(await next, ['reply:next']);
    expect(fixture.requests('initialize'), hasLength(1));
  });

  test('空闲时反复停止保留健康连接', () async {
    final transport = fixture.transport();
    await transport.connect();
    transport.stop();
    await transport.connect();
    transport.stop();
    expect(await transport.send('still-connected').toList(), ['reply:still-connected']);
    expect(fixture.requests('initialize'), hasLength(1));
    expect(fixture.requests('session/cancel'), isEmpty);
  });

  test('resetSession 在同一进程明确创建新上下文', () async {
    final transport = fixture.transport();
    await transport.send('old').drain<void>();
    transport.resetSession();
    await transport.send('new').drain<void>();
    expect(await transport.send('history').toList(), ['new']);
    final prompts = fixture.requests('session/prompt');
    expect(
      (prompts[0]['params'] as Map)['sessionId'],
      isNot((prompts[1]['params'] as Map)['sessionId']),
    );
    expect(fixture.requests('initialize'), hasLength(1));
    expect(fixture.requests('session/resume'), isEmpty);
  });

  test('工作区优先使用环境变量，并统一用于进程、initialize 和沙箱', () async {
    final envWorkspace = '${fixture.home.path}/env-workspace';
    final explicitWorkspace = '${fixture.home.path}/explicit-workspace';
    final transport = fixture.transport(
      environment: {'ONDRA_WORKSPACE_ROOT': envWorkspace},
      workingDirectory: explicitWorkspace,
    );

    await transport.connect();

    final start = fixture.records.singleWhere((r) => r['event'] == 'start');
    final childWorkspace = start['cwd'] as String;
    expect(realPath(childWorkspace), realPath(envWorkspace));
    expect(realPath(start['workspaceRoot'] as String), realPath(envWorkspace));
    expect(
      fixture.requests('initialize').single['params']['cwd'],
      envWorkspace,
    );
    expect(Directory(envWorkspace).existsSync(), isTrue);
  });

  test('未配置环境变量时使用显式 workingDirectory 并保持三处一致', () async {
    final explicitWorkspace = '${fixture.home.path}/explicit-workspace';
    final transport = fixture.transport(workingDirectory: explicitWorkspace);

    await transport.connect();

    final start = fixture.records.singleWhere((r) => r['event'] == 'start');
    final childWorkspace = start['cwd'] as String;
    expect(realPath(childWorkspace), realPath(explicitWorkspace));
    expect(
      realPath(start['workspaceRoot'] as String),
      realPath(explicitWorkspace),
    );
    expect(
      fixture.requests('initialize').single['params']['cwd'],
      explicitWorkspace,
    );
  });

  test('未配置工作区时默认落在家目录下的应用私有目录', () async {
    final transport = fixture.transport();

    await transport.connect();

    final expected = '${fixture.home.path}/.ondra/workspace';
    final start = fixture.records.singleWhere((r) => r['event'] == 'start');
    final childWorkspace = start['cwd'] as String;
    expect(realPath(childWorkspace), realPath(expected));
    expect(realPath(start['workspaceRoot'] as String), realPath(expected));
    expect(realPath(fixture.requests('initialize').single['params']['cwd'] as String), realPath(expected));
  });

  test('resetSession 会结束活动流，下一次发送建立全新上下文', () async {
    final transport = fixture.transport();
    final pending = expectLater(
      transport.send('hang-turn').toList(),
      throwsA(stateError('已停止')),
    );
    await fixture.waitForRequest('session/prompt');
    transport.resetSession();
    final next = transport.send('new').toList();
    await pending;
    expect(await next, ['reply:new']);
    expect(await transport.send('history').toList(), ['new']);
    expect(fixture.requests('session/resume'), isEmpty);
  });

  test('取消 send 订阅也释放活动轮次，随后可重连并恢复上下文', () async {
    final transport = fixture.transport();
    final subscription = transport.send('hang-turn').listen((_) {});
    await fixture.waitForRequest('session/prompt');
    await subscription.cancel();
    expect(await transport.send('history').toList(), ['hang-turn']);
    expect(fixture.requests('session/resume'), isEmpty);
  });

  test('空闲进程异常退出也清除连接，下次发送自动 resume', () async {
    final transport = fixture.transport();
    expect(await transport.send('exit-idle').toList(), ['reply:exit-idle']);
    await fixture.waitFor(() => transport.lastError != null);
    expect(transport.lastError, contains('exit 21'));
    expect(await transport.send('history').toList(), ['exit-idle']);
    expect(fixture.requests('session/resume'), hasLength(1));
    expect(transport.lastError, isNull);
  });

  test('stop 后 resetSession 不恢复旧会话', () async {
    final transport = fixture.transport();
    await transport.send('old').drain<void>();
    transport.stop();
    transport.resetSession();
    await transport.send('new').drain<void>();
    expect(await transport.send('history').toList(), ['new']);
    expect(fixture.requests('session/resume'), isEmpty);
  });

  test('resume 失败明确报错，下一次连接仍恢复原 sessionId', () async {
    final transport = fixture.transport(scenario: 'reject-resume-once');
    await transport.send('old').drain<void>();
    await transport.close();
    await expectLater(
      transport.send('not-sent').toList(),
      throwsA(stateError('resume rejected')),
    );
    expect(await transport.send('history').toList(), ['old']);
    expect(fixture.requests('session/prompt'), hasLength(2));
    final resumes = fixture.requests('session/resume');
    expect(resumes, hasLength(2));
    expect(resumes[0]['params'], resumes[1]['params']);
    fixture.expectRetiredBeforeRestart();
  });

  test('初始化异常退出立即结清 pending，重连成功', () async {
    final transport = fixture.transport(scenario: 'exit-initialize-once');
    await expectLater(transport.connect(), throwsA(stateError('exit 23')));
    expect(
      transport.lastError,
      contains('内核进程已退出（exit 23）：fixture initialization crash'),
      reason: 'Node 版本横幅不能把真正的 stderr 错误挤出提示',
    );
    expect(await transport.send('ok').toList(), ['reply:ok']);
    expect(fixture.requests('initialize'), hasLength(2));
  });

  for (final command in ['exit-prompt', 'exit-turn']) {
    test('$command 异常退出报错并可自动恢复会话', () async {
      final transport = fixture.transport();
      await expectLater(
        transport.send(command).toList(),
        throwsA(stateError('内核进程已退出')),
      );
      expect(await transport.send('history').toList(), [command]);
      expect(fixture.requests('session/resume'), hasLength(1));
      fixture.expectRetiredBeforeRestart();
    });
  }

  test('turn/end 的真实 API 错误从错误通道返回，不泄露 reasoning', () async {
    final transport = fixture.transport();
    await expectLater(
      transport.send('api-error'),
      emitsInOrder([
        emitsError(stateError('API quota exceeded（quota_exceeded）')),
        emitsDone,
      ]),
    );
    expect(transport.lastError, contains('quota_exceeded'));
    expect(await transport.send('ok').toList(), ['reply:ok']);
    expect(fixture.requests('initialize'), hasLength(1));
  });

  test('部分正文后的 API 错误仍明确失败', () async {
    final transport = fixture.transport();
    await expectLater(
      transport.send('partial-error'),
      emitsInOrder([
        'partial',
        emitsError(stateError('API quota exceeded')),
        emitsDone,
      ]),
    );
  });

  test('prompt JSON-RPC 拒绝不是模型回答', () async {
    final transport = fixture.transport();
    await expectLater(
      transport.send('rpc-error'),
      emitsInOrder([emitsError(stateError('prompt rejected（403）')), emitsDone]),
    );
    expect(await transport.send('ok').toList(), ['reply:ok']);
  });

  test('initialize 请求超时会清理并允许重连', () async {
    final transport = fixture.transport(
      scenario: 'hang-initialize-once',
      requestTimeout: const Duration(milliseconds: 180),
      startupTimeout: const Duration(seconds: 2),
    );
    await expectLater(transport.connect(), throwsA(isA<TimeoutException>()));
    expect(transport.lastError, contains('initialize'));
    expect(await transport.send('ok').toList(), ['reply:ok']);
    fixture.expectRetiredBeforeRestart();
  });

  test('prompt 请求超时明确失败，不静默成功，重启后 resume', () async {
    final transport = fixture.transport(
      requestTimeout: const Duration(milliseconds: 180),
      startupTimeout: const Duration(seconds: 3),
    );
    await expectLater(
      transport.send('hang-prompt'),
      emitsInOrder([emitsError(isA<TimeoutException>()), emitsDone]),
    );
    expect(transport.lastError, contains('session/prompt'));
    expect(await transport.send('history').toList(), ['hang-prompt']);
    expect(fixture.requests('session/resume'), hasLength(1));
  });

  test('轮次超时明确失败并结束已有部分输出，下一轮自动恢复', () async {
    final transport = fixture.transport(
      turnTimeout: const Duration(milliseconds: 180),
    );
    await expectLater(
      transport.send('partial-hang'),
      emitsInOrder(['partial', emitsError(isA<TimeoutException>()), emitsDone]),
    );
    expect(transport.lastError, contains('turn/end'));
    expect(await transport.send('history').toList(), ['partial-hang']);
  });

  test('只统计当前 session usage，其他 session 不影响文本、结束或耗时', () async {
    final transport = fixture.transport();
    final usage = <StepUsage>[];
    final sub = transport.usage.listen(usage.add);
    addTearDown(sub.cancel);
    expect(await transport.send('usage').toList(), ['reply:usage']);
    expect(usage, hasLength(1));
    expect(usage.single.tokens.inputTokens, 10);
    expect(usage.single.tokens.outputTokens, 20);
    expect(usage.single.tokens.cacheReadTokens, 5);
    expect(usage.single.elapsed, const Duration(seconds: 2));
    transport.stop();
    expect(await transport.send('ok').toList(), ['reply:ok']);
    expect(usage, hasLength(1), reason: 'resume 回放不能重复记账');
  });

  test('所有附件缺失或不支持时只报明确错误，不产出伪回复或残缺请求', () async {
    final transport = fixture.transport();
    await expectLater(
      transport.send(
        'describe',
        attachments: [
          ChatAttachment(
            path: '${fixture.home.path}/missing.png',
            name: 'missing.png',
          ),
          ChatAttachment(
            path: '${fixture.home.path}/notes.txt',
            name: 'notes.txt',
          ),
        ],
      ),
      emitsInOrder([
        emitsError(stateError('附件发送失败：missing.png（无法读取）、notes.txt（不支持的附件类型）')),
        emitsDone,
      ]),
    );
    expect(fixture.requests('session/prompt'), isEmpty);
    expect(fixture.records, isEmpty);
    expect(await transport.send('ok').toList(), ['reply:ok']);
  });

  test('有效图片按 base64 发送；混合无效附件时整次发送失败而非偷偷丢附件', () async {
    final transport = fixture.transport();
    final file = File('${fixture.home.path}/pixel.png');
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jS1sAAAAASUVORK5CYII=',
    );
    await file.writeAsBytes(bytes);
    final attachment = ChatAttachment(path: file.path, name: 'pixel.png');
    expect(await transport.send('image', attachments: [attachment]).toList(), [
      'reply:image',
    ]);
    final params = fixture.requests('session/prompt').single['params'] as Map;
    expect((params['contentBlocks'] as List)[1], {
      'type': 'image',
      'data': base64Encode(bytes),
      'mimeType': 'image/png',
      'name': 'pixel.png',
    });
    await expectLater(
      transport.send(
        'mixed',
        attachments: [
          attachment,
          ChatAttachment(
            path: '${fixture.home.path}/missing.jpg',
            name: 'missing.jpg',
          ),
        ],
      ),
      emitsInOrder([emitsError(stateError('missing.jpg')), emitsDone]),
    );
    expect(fixture.requests('session/prompt'), hasLength(1));
  });

  test('环境同时隔离 HOME 日志、DSH_HOME、PATH 和启动参数', () async {
    final automatic = File('${fixture.home.path}/custom-kernel/profiles/ondra/desktop-model.patch.yml');
    automatic.parent.createSync(recursive: true);
    automatic.writeAsStringSync('[]');
    final transport = fixture.transport(
      dshHome: '${fixture.home.path}/custom-kernel',
    );
    await transport.connect();
    final start = fixture.records.singleWhere(
      (record) => record['event'] == 'start',
    );
    expect(start['home'], fixture.home.path);
    expect(start['dshHome'], '${fixture.home.path}/custom-kernel');
    expect(start['marker'], 'isolated');
    expect(start['args'], ['--fixture-argument', '--profile', 'ondra', '--patch', automatic.path]);
    final separator = Platform.isWindows ? ';' : ':';
    expect(
      (start['path'] as String).split(separator).first,
      File(node).parent.path,
    );
    expect(
      await File('${fixture.home.path}/.ondra/logs/transport.log')
          .readAsString(),
      contains('initialize ok'),
    );
    expect(transport.lastError, isNull, reason: 'Node 警告不能冒充失败');
  });

  test('安卓维护不会中断回复，完成后先正常停机再写入并续聊', () async {
    final transport = fixture.transport(activePersona: 'hero');
    transport.preparePersona('hero');
    final client = ChatClient(transport: transport, history: MemoryChatHistoryStore());
    addTearDown(client.dispose);
    final maintenance = DataMaintenance()
      ..pause = (() => client.pauseKernel(graceful: true))
      ..closeTransport = client.closeTransport
      ..resume = client.resumeKernel;
    addTearDown(maintenance.dispose);
    await client.connect();
    final id = transport.sessionId;
    final reply = client.send('等待完成');
    expect(client.busy, isTrue);
    var wrote = false;
    await expectLater(
      maintenance.run(() async => wrote = true),
      throwsA(stateError('回复')),
    );
    expect(wrote, isFalse);
    expect(maintenance.locked, isFalse);
    expect(await reply, SendOutcome.sent);
    expect(client.messages.last.text, 'reply:等待完成');
    expect(fixture.requests('shutdown'), isEmpty);
    await maintenance.run(() async {
      expect(fixture.requests('shutdown'), hasLength(1));
      expect(transport.isConnected, isFalse);
      wrote = true;
    });
    expect(wrote, isTrue);
    expect(client.connected, isTrue);
    expect(transport.sessionId, id);
    expect(await client.send('history'), SendOutcome.sent);
    expect(client.messages.last.text, '等待完成');
    await client.closeTransport();
  });

  test('close 先发 shutdown 并等进程落盘退出，再释放连接', () async {
    final transport = fixture.transport(shutdownDelayMs: 450);
    await transport.send('final').drain<void>();

    final closeAt = DateTime.now();
    await transport.close();
    final elapsed = DateTime.now().difference(closeAt);

    expect(fixture.requests('shutdown'), hasLength(1));
    // Windows 强杀不写 exit 事件，liveProcesses 恒非空，此断言只在能观测退出轨迹的平台成立。
    if (!Platform.isWindows) expect(fixture.liveProcesses, isEmpty);
    expect(
      elapsed,
      greaterThanOrEqualTo(const Duration(milliseconds: 300)),
      reason: 'shutdown 应答后仍需等待内核自己写完会话再退出',
    );
  });

  test('stop 只中断本轮，不触发内核 shutdown', () async {
    final transport = fixture.transport();
    await transport.send('first').drain<void>();
    transport.stop();
    expect(await transport.send('history').toList(), ['first']);
    expect(fixture.requests('shutdown'), isEmpty);
  });

  test('内核拒绝 shutdown 时仍强制退出连接', () async {
    final transport = fixture.transport(scenario: 'fail-shutdown');
    await transport.connect();
    await transport.close();
    expect(fixture.requests('shutdown'), hasLength(1));
    // Windows 强杀不写 exit 事件，liveProcesses 恒非空，此断言只在能观测退出轨迹的平台成立。
    if (!Platform.isWindows) expect(fixture.liveProcesses, isEmpty);
  });

  test('shutdown 无应答时按 closeTimeout 兜底终止', () async {
    final transport = fixture.transport(
      scenario: 'hang-shutdown',
      closeTimeout: const Duration(milliseconds: 180),
    );
    await transport.connect();
    final close = transport.close();
    await expectLater(close, completes);
    expect(fixture.requests('shutdown'), hasLength(1));
    // Windows 强杀不写 exit 事件，liveProcesses 恒非空，此断言只在能观测退出轨迹的平台成立。
    if (!Platform.isWindows) expect(fixture.liveProcesses, isEmpty);
  });
}

class _Fixture {
  _Fixture(this.home, this.node);

  final Directory home;
  final String node;
  StdioDshTransport? _transport;

  StdioDshTransport transport({
    String? activePersona,
    String? Function()? boundPersonaId,
    KernelStatus? statusEvents,
    void Function(DshTransport, String)? onDisconnected,
    String scenario = '',
    bool desktopProactive = false,
    int exitDelayMs = 0,
    String? dshHome,
    List<String>? binaryArgs,
    Duration requestTimeout = const Duration(seconds: 3),
    Duration? startupTimeout,
    Duration turnTimeout = const Duration(seconds: 3),
    Duration closeTimeout = const Duration(seconds: 3),
    int shutdownDelayMs = 0,
    Map<String, String> environment = const {},
    String? workingDirectory,
  }) {
    final kernelHome = dshHome ?? '${home.path}/.ondra/dsh';
    final profile = Directory('$kernelHome/profiles/ondra')
      ..createSync(recursive: true);
    // 模拟设置页先保存选择，再停机绑定。否则随包种子会补入默认角色，
    // 导致连接在握手前就因资料与会话不匹配而被正确拦下。
    if (activePersona != null) {
      File('${profile.path}/cordis.patch.yml').writeAsStringSync('''
- insert:
    - id: ondra-persona-loader
      name: '@ondra/cordis-plugin-ondra-persona-loader'
      config:
        active-persona: $activePersona
''');
    }
    return _transport = StdioDshTransport(
      boundPersonaId: boundPersonaId,
      statusEvents: statusEvents,
      onDisconnected: onDisconnected,
      desktopProactive: desktopProactive,
      inheritLoginShellEnvironment: false,
      binary: node,
      binaryArgs: [
        ...?binaryArgs,
        if (binaryArgs == null) ...[
          File('test/support/stdio_protocol_fixture.mjs').absolute.path,
          '--fixture-argument',
        ],
      ],
      environment: {
        'HOME': home.path,
        'USERPROFILE': home.path,
        'PATH': Platform.environment['PATH'] ?? '',
        if (Platform.environment['SystemRoot'] case final String root)
          'SystemRoot': root,
        'ONDRA_DSH_HOME': ?dshHome,
        'FIXTURE_HOME': home.path,
        'FIXTURE_SCENARIO': scenario,
        'FIXTURE_MARKER': 'isolated',
        'FIXTURE_EXIT_DELAY_MS': '$exitDelayMs',
        'FIXTURE_SHUTDOWN_DELAY_MS': '$shutdownDelayMs',
        ...environment,
      },
      requestTimeout: requestTimeout,
      startupTimeout: startupTimeout,
      turnTimeout: turnTimeout,
      closeTimeout: closeTimeout,
      workingDirectory: workingDirectory,
    );
  }

  List<Map<String, dynamic>> get records {
    final file = File('${home.path}/protocol.jsonl');
    if (!file.existsSync()) return [];
    final lines = file.readAsLinesSync();
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      try {
        final decoded = jsonDecode(line);
        if (decoded is Map<String, dynamic>) out.add(decoded);
      } on FormatException {
        // 子进程用 appendFileSync 追加整行；轮询读取偶尔可能撞上尚未写完的
        // 最后一行。只放过最后一行，下一轮轮询会读到完整内容；前面的坏行仍失败。
        if (i == lines.length - 1) break;
        rethrow;
      }
    }
    return out;
  }

  List<Map<String, dynamic>> requests(String method) => records
      .where(
        (record) => record['event'] == 'request' && record['method'] == method,
      )
      .toList();

  Future<void> waitForPrompt(String text) => waitFor(() => requests(
    'session/prompt',
  ).any((request) => (request['params'] as Map)['contentBlocks'].any(
    (block) => block['text'] == text,
  )));

  Future<void> waitForRequest(String method) =>
      waitFor(() => requests(method).isNotEmpty);

  Future<void> waitFor(bool Function() predicate) async {
    // Full-suite concurrency can spawn dozens of child processes at once; a
    // 5s deadline occasionally expired while Node was still starting. 15s is
    // still far below the test timeout and keeps genuine hangs failing loudly.
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (!predicate()) {
      if (DateTime.now().isAfter(deadline)) {
        throw TimeoutException('fixture protocol event not received');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  // On Windows TerminateProcess skips Node's exit handlers. The OS owns
  // process liveness when the child could not append its final trace record.
  bool _aliveOnWindows(int pid) {
    final result = Process.runSync('tasklist.exe', ['/fi', 'PID eq $pid', '/fo', 'csv', '/nh']);
    if (result.exitCode != 0) throw StateError('无法核对测试子进程 $pid');
    return result.stdout.toString().contains(',"$pid",');
  }

  void expectRetiredBeforeRestart() {
    final trace = records;
    int? previous;
    for (var i = 0; i < trace.length; i++) {
      if (trace[i]['event'] != 'start') continue;
      if (previous != null && Platform.isWindows) {
        expect(_aliveOnWindows(previous), false);
      } else if (previous != null) {
        expect(
          trace
              .take(i)
              .any(
                (record) =>
                    record['event'] == 'exit' && record['pid'] == previous,
              ),
          isTrue,
        );
      }
      previous = trace[i]['pid'] as int;
    }
  }

  Set<int> get liveProcesses {
    final trace = records;
    final started = trace
        .where((record) => record['event'] == 'start')
        .map((record) => record['pid'] as int)
        .toSet();
    final exited = trace
        .where((record) => record['event'] == 'exit')
        .map((record) => record['pid'] as int)
        .toSet();
    final missing = started.difference(exited);
    return Platform.isWindows ? missing.where(_aliveOnWindows).toSet() : missing;
  }

  Future<void> dispose() async {
    await _transport?.close();
    await waitFor(() => liveProcesses.isEmpty);
    await home.delete(recursive: true);
  }
}
