import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_stub.dart';

ChatKernelLink link({
  String sessionId = 'sess-1',
  String role = 'user',
  String kind = 'prompt',
  int part = 0,
  String kernelId = 'k-1',
  String? localId = 'l-1',
  String? batchId,
  int at = 1,
}) => ChatKernelLink(
  sessionId: sessionId,
  role: role,
  kind: kind,
  part: part,
  kernelId: kernelId,
  localId: localId,
  batchId: batchId,
  at: at,
);

ChatHistoryRecord record({
  String role = 'user',
  String text = '正文',
  String? localId,
  String? sessionId = 'sess-1',
}) => ChatHistoryRecord(
  role: role,
  text: text,
  at: 1,
  localId: localId,
  sessionId: sessionId,
);

void main() {
  // 关联旁挂与历史同目录、同 `.jsonl` 后缀，才能被备份与迁移的扩展名白名单
  // 一并带走（history.jsonl → history.links.jsonl）。
  String linkPathOf(String historyPath) =>
      historyPath.replaceFirst(RegExp(r'\.jsonl$'), '.links.jsonl');
  group('关联行格式', () {
    test('只写编号与定位字段，不写任何正文', () {
      final raw = link(localId: 'l-1').toJson();
      expect(raw.keys, containsAll(['v', 'sessionId', 'role', 'kind', 'part',
          'kernelId', 'localId', 'at']));
      expect(raw.containsKey('text'), isFalse);
      final encoded = jsonEncode(raw);
      expect(encoded.contains('正文'), isFalse);
    });

    test('不可信的行一律丢弃，不猜', () {
      expect(ChatKernelLink.fromJson(null), isNull);
      expect(ChatKernelLink.fromJson('x'), isNull);
      expect(ChatKernelLink.fromJson(<String, Object?>{}), isNull);
      // 版本不符。
      expect(ChatKernelLink.fromJson(link().toJson()..['v'] = 2), isNull);
      // 方向只认 user / assistant。
      expect(ChatKernelLink.fromJson(link().toJson()..['role'] = 'system'),
          isNull);
      // 分段不能为负。
      expect(ChatKernelLink.fromJson(link().toJson()..['part'] = -1), isNull);
      // 编号不能为空。
      expect(ChatKernelLink.fromJson(link().toJson()..['kernelId'] = ''), isNull);
      // 缺少会话。
      expect(ChatKernelLink.fromJson(link().toJson()..['sessionId'] = ''),
          isNull);
      // 缺少时间。
      expect(ChatKernelLink.fromJson(link().toJson()..remove('at')), isNull);
    });

    test('往返解析保持全部字段', () {
      final original = link(
        sessionId: 'sess-9',
        role: 'assistant',
        kind: 'message',
        part: 1,
        kernelId: 'amsg-3',
        localId: 'l-7',
        batchId: 'b-2',
        at: 42,
      );
      final decoded = ChatKernelLink.fromJson(
        jsonDecode(jsonEncode(original.toJson())),
      );
      expect(decoded, isNotNull);
      expect(decoded!.sessionId, 'sess-9');
      expect(decoded.role, 'assistant');
      expect(decoded.kind, 'message');
      expect(decoded.part, 1);
      expect(decoded.kernelId, 'amsg-3');
      expect(decoded.localId, 'l-7');
      expect(decoded.batchId, 'b-2');
      expect(decoded.at, 42);
    });

    test('缺失本地编号的行解析为孤立关联', () {
      final raw = link().toJson()..remove('localId');
      final decoded = ChatKernelLink.fromJson(raw);
      expect(decoded, isNotNull);
      expect(decoded!.localId, isNull);
    });
  });

  group('关联查询', () {
    test('连发：一条内核编号对多条本地记录，全部取回', () {
      final links = [
        link(localId: 'l-1', kernelId: 'msg-5', batchId: 'b-1'),
        link(localId: 'l-2', kernelId: 'msg-5', batchId: 'b-1'),
      ];
      final hits = kernelLinksFor(links,
          sessionId: 'sess-1', role: 'user', localId: 'l-1');
      expect(hits.map((l) => l.kernelId), ['msg-5']);
      // 只按 localId 取会漏掉 l-2；这里两条分别命中同一个内核编号。
      expect(
        kernelLinksFor(links,
            sessionId: 'sess-1', role: 'user', localId: 'l-2').single.kernelId,
        'msg-5',
      );
    });

    test('重试：同一位置出现两个内核编号时不猜', () {
      final links = [
        link(localId: 'l-1', kernelId: 'msg-1'),
        link(localId: 'l-1', kernelId: 'msg-2'),
      ];
      expect(
        kernelLinksFor(links,
            sessionId: 'sess-1', role: 'user', localId: 'l-1'),
        hasLength(2),
      );
      expect(
        uniqueKernelLink(links,
            sessionId: 'sess-1', role: 'user', localId: 'l-1', part: 0),
        isNull,
      );
    });

    test('恰好一个编号时才认，且按方向与分段隔离', () {
      final links = [
        link(localId: 'l-1', kernelId: 'msg-1', role: 'user', part: 0),
        link(
          localId: 'l-9',
          kernelId: 'amsg-2',
          role: 'assistant',
          kind: 'message',
          part: 1,
        ),
      ];
      expect(
        uniqueKernelLink(links,
                sessionId: 'sess-1', role: 'user', localId: 'l-1', part: 0)!
            .kernelId,
        'msg-1',
      );
      // 换方向：同一个本地编号在助手侧没有命中。
      expect(
        uniqueKernelLink(links,
            sessionId: 'sess-1', role: 'assistant', localId: 'l-1', part: 0),
        isNull,
      );
      // 分段不匹配：l-9 的分段是 1，查 0 没有命中。
      expect(
        uniqueKernelLink(links,
            sessionId: 'sess-1', role: 'assistant', localId: 'l-9', part: 0),
        isNull,
      );
      expect(
        uniqueKernelLink(links,
                sessionId: 'sess-1',
                role: 'assistant',
                localId: 'l-9',
                part: 1)!
            .kernelId,
        'amsg-2',
      );
    });

    test('迟到或孤立的关联不认到别的消息头上', () {
      final links = [link(localId: 'ghost', kernelId: 'msg-1')];
      // 历史里没有 ghost 这条记录：宁可没有编号，也不误认。
      expect(
        resolveKernelLink(links, [record(localId: 'l-1')],
            sessionId: 'sess-1', role: 'user', localId: 'ghost', part: 0),
        isNull,
      );
      // 历史里确有这条记录时才认。
      expect(
        resolveKernelLink(links, [record(localId: 'ghost')],
                sessionId: 'sess-1', role: 'user', localId: 'ghost', part: 0)!
            .kernelId,
        'msg-1',
      );
      // 记录自己的会话编号为空（首轮在绑定会话前就落了盘）也照样认。
      expect(
        resolveKernelLink(links, [record(localId: 'ghost', sessionId: null)],
                sessionId: 'sess-1', role: 'user', localId: 'ghost', part: 0)!
            .kernelId,
        'msg-1',
      );
      // 历史记录属于别的会话时同样不认。
      expect(
        resolveKernelLink(links, [record(localId: 'ghost', sessionId: 'other')],
            sessionId: 'sess-1', role: 'user', localId: 'ghost', part: 0),
        isNull,
      );
    });
  });

  group('内存存储', () {
    test('追加、读回与清空都覆盖关联，且与历史同步', () async {
      final store = MemoryChatHistoryStore();
      await store.append([record(localId: 'l-1')]);
      await store.appendKernelLinks([link(localId: 'l-1', kernelId: 'msg-1')]);
      final loaded = await store.loadKernelLinks();
      expect(loaded.links.single.kernelId, 'msg-1');
      await store.clear();
      expect((await store.load()).isEmpty, isTrue);
      expect((await store.loadKernelLinks()).isEmpty, isTrue);
    });
  });

  group('落盘存储', () {
    late Directory temp;
    late String path;
    late JsonlChatHistoryStore store;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('ondra-links-');
      path = '${temp.path}/role-a/history.jsonl';
      store = JsonlChatHistoryStore(path: path);
    });

    tearDown(() => temp.deleteSync(recursive: true));

    test('关联写到与历史同目录的旁挂文件，正文不落地', () async {
      await store.append([record(localId: 'l-1', text: '机密正文')]);
      await store.appendKernelLinks([
        link(localId: 'l-1', kernelId: 'msg-1', batchId: 'b-1'),
      ]);
      final sidecar = File(linkPathOf(path));
      expect(sidecar.existsSync(), isTrue);
      final text = sidecar.readAsStringSync();
      expect(text.contains('机密正文'), isFalse);
      expect(text.contains('msg-1'), isTrue);
      // 旁挂与历史同目录：随该角色的历史一起被备份、迁移与恢复。
      expect(sidecar.parent.path, File(path).parent.path);
    });

    test('重开（新存储实例）仍能读回关联', () async {
      await store.append([record(localId: 'l-1')]);
      await store.appendKernelLinks([
        link(localId: 'l-1', kernelId: 'msg-1'),
      ]);
      final reopened = JsonlChatHistoryStore(path: path);
      final loaded = await reopened.loadKernelLinks();
      expect(loaded.links.single.localId, 'l-1');
      expect(loaded.links.single.kernelId, 'msg-1');
    });

    test('旧存档没有关联文件时读回空，不抛错', () async {
      await store.append([record(localId: 'l-1')]);
      expect(File(linkPathOf(path)).existsSync(), isFalse);
      expect((await store.loadKernelLinks()).isEmpty, isTrue);
    });

    test('坏行跳过并计数，不让一行带走整份关联', () async {
      await store.appendKernelLinks([link(localId: 'l-1', kernelId: 'msg-1')]);
      File(linkPathOf(path)).writeAsStringSync(
        'not-json\n{"v":9}\n',
        mode: FileMode.append,
      );
      final loaded = await store.loadKernelLinks();
      expect(loaded.links.single.kernelId, 'msg-1');
      expect(loaded.dropped, 2);
    });

    test('清空历史时同步清掉关联，不留指向空消息的编号', () async {
      await store.append([record(localId: 'l-1')]);
      await store.appendKernelLinks([
        link(localId: 'l-1', kernelId: 'msg-1'),
      ]);
      await store.clear();
      expect(File(path).existsSync(), isFalse);
      expect(File(linkPathOf(path)).existsSync(), isFalse);
      expect((await store.loadKernelLinks()).isEmpty, isTrue);
    });
  });
}
