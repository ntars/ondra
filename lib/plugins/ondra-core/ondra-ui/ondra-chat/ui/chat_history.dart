/// 聊天历史的落盘与重开（W01 的前置能力）。
///
/// ## 为什么单独一个文件
///
/// `ChatMessage` 活在界面层（有 `streaming`、`placeholder` 这些瞬态字段），
/// 落盘只记已提交的用户消息、实际展示的回复和投递状态。两者混在一起，
/// 迟早会有人把 `streaming: true` 写进磁盘，重开时整屏气泡永远转圈。
///
/// ## 格式
///
/// JSONL，一行一条。选它而不是整份 JSON 数组，理由只有一个：
/// **追加写不需要读回整份文件**。聊天是持续的，整份重写在几百轮之后会变成
/// 每次说话都重写 1 MB。
///
/// 代价是「写坏一行」——所以读的时候逐行解析，坏行跳过并记下条数，
/// 不让一行坏数据带走整段历史。
library;

import 'dart:convert';
import 'dart:math';

/// 一条落盘的历史。
class ChatHistoryRecord {
  const ChatHistoryRecord({
    required this.role,
    required this.text,
    required this.at,
    this.segments,
    this.deliveryId,
    this.batchId,
    this.attachmentNames = const [],
    this.sessionId,
    this.localId,
  });

  /// `user`、`assistant`、`system`，以及新对话的 `session` 分隔记录。
  final String role;

  final String text;

  /// 毫秒时间戳（本地时钟）。
  final int at;

  /// 早期历史和主动消息可能在一条记录中带多个段落。聊天回复按气泡逐条写入，
  /// 这样两条回复之间的用户消息在重新打开后仍留在原处。
  final List<String>? segments;
  // Independent of proactive delivery IDs and kernel session IDs. Each batch
  // may contain several user messages and several displayed assistant bubbles.
  final String? batchId;
  final List<String> attachmentNames;
  final String? deliveryId;
  final String? sessionId;

  /// 仅供**本机**定位气泡的本地记录编号，不进模型请求、记忆输入或导出的正文。
  ///
  /// 旧存档没有这个字段，解析为 null。**不给旧记录补号**：缺号就是缺号，
  /// 关联查询遇到 `localId` 为空或不存在于历史的行按孤立关联处理，不猜。
  final String? localId;

  Map<String, Object?> toJson() => <String, Object?>{
    'role': role,
    'text': text,
    'at': at,
    if (batchId != null) 'batchId': batchId,
    if (attachmentNames.isNotEmpty) 'attachmentNames': attachmentNames,
    if (deliveryId != null) 'deliveryId': deliveryId,
    if (sessionId != null) 'sessionId': sessionId,
    if (segments != null && segments!.isNotEmpty) 'seg': segments,
    if (localId != null) 'localId': localId,
  };

  /// 解析一行。不可信的数据一律返回 `null`（调用方据此计数）。
  static ChatHistoryRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final role = raw['role'];
    final text = raw['text'];
    final at = raw['at'];
    if (role is! String || role.isEmpty) return null;
    if (text is! String) return null;
    if (at is! int) return null;
    final seg = raw['seg'];
    List<String>? segments;
    if (seg is List && seg.isNotEmpty) {
      segments = <String>[
        for (final part in seg)
          if (part is String && part.isNotEmpty) part,
      ];
      if (segments.isEmpty) segments = null;
    }
    return ChatHistoryRecord(role: role, text: text, at: at, segments: segments,
        batchId: raw['batchId'] is String ? raw['batchId'] as String : null,
        attachmentNames: raw['attachmentNames'] is List
            ? (raw['attachmentNames'] as List).whereType<String>().toList()
            : const [],
        deliveryId: raw['deliveryId'] is String ? raw['deliveryId'] as String : null,
        sessionId: raw['sessionId'] is String ? raw['sessionId'] as String : null,
        localId: raw['localId'] is String ? raw['localId'] as String : null);
  }
}

/// 读回的结果：历史 + 这次读的时候丢了多少行。
///
/// `dropped` 不是内部指标：界面要能说「有 N 行历史读不出来」。
/// 悄悄丢掉的坏行会让用户以为「前几天说的话不见了」而找不到任何解释。
class ChatHistoryLoad {
  const ChatHistoryLoad({required this.records, this.dropped = 0});

  final List<ChatHistoryRecord> records;
  final int dropped;

  bool get isEmpty => records.isEmpty;
}

/// 历史存储。两个实现：落盘（桌面）与只在内存（浏览器预览）。
abstract interface class ChatHistoryStore {
  /// 读回全部历史。文件不存在返回空，不抛错。
  Future<ChatHistoryLoad> load();

  /// 按展示顺序追加记录。写失败不抛错。
  Future<void> append(List<ChatHistoryRecord> records);

  /// 清空（「新建对话」或隐私操作）。
  Future<void> clear();

  /// 读回全部「本地记录 ↔ 内核编号」关联。文件不存在返回空，不抛错。
  ///
  /// 旧版本的存档没有这个文件，读回空列表即可——旧数据不补号、不猜配。
  Future<ChatKernelLinkLoad> loadKernelLinks();

  /// 按发生顺序追加关联。写失败不抛错（关联是附加物，不是聊天前置条件）。
  Future<void> appendKernelLinks(List<ChatKernelLink> links);
}

/// 一条「本地记录 ↔ 内核消息编号」的关联。
///
/// 只记编号与定位字段，**不含任何正文**：内核编号是给界面层定位用的，
/// 混进正文就会跟着进模型请求、记忆输入和导出。
///
/// 关系是**多对多**，不能当成一对一：
/// - 一条内核消息可能对应多条本地记录（连发被合并成一次 `session/prompt`）；
/// - 一条本地记录也可能对应多条内核消息（失败后重试再次提交）。
/// 所以查询必须按（角色所有者由文件范围限定、内核会话、方向、本地编号、分段）
/// 取**全部**命中，禁止只按 `localId` 取首条或末条。
class ChatKernelLink {
  const ChatKernelLink({
    required this.sessionId,
    required this.role,
    required this.kind,
    required this.part,
    required this.kernelId,
    this.localId,
    this.batchId,
    this.deliveryId,
    required this.at,
  });

  /// 关联文件的行版本。版本不符的行按坏行丢弃，不猜。
  static const version = 1;

  /// 内核会话编号。
  final String sessionId;

  /// 方向：`user` 或 `assistant`。
  final String role;

  /// 编号来源：用户是 `prompt`（`session/prompt` 回执），助手是 `message`
  /// （`assistant/message` 事件里助手消息自己的编号）。
  final String kind;

  /// 分段序号。用户消息恒为 0；助手按该条内核消息内的正文块顺序从 0 起。
  final int part;

  /// 内核消息编号（原生 ID）。不是本地自造的号。
  final String kernelId;

  /// 本地记录编号。缺失时这一行是孤立关联，查询返回 null，不猜。
  final String? localId;

  /// 同一批连发共用的批次编号，用来区分批次。
  final String? batchId;

  /// 主动消息投递编号（仅主动消息可能有）。
  final String? deliveryId;

  /// 写入时刻（毫秒）。
  final int at;

  Map<String, Object?> toJson() => <String, Object?>{
    'v': version,
    'sessionId': sessionId,
    'role': role,
    'kind': kind,
    'part': part,
    'kernelId': kernelId,
    if (localId != null) 'localId': localId,
    if (batchId != null) 'batchId': batchId,
    if (deliveryId != null) 'deliveryId': deliveryId,
    'at': at,
  };

  /// 解析一行。不可信的数据一律返回 `null`（调用方据此计数）。
  static ChatKernelLink? fromJson(Object? raw) {
    if (raw is! Map) return null;
    if (raw['v'] != version) return null;
    final sessionId = raw['sessionId'];
    final role = raw['role'];
    final kind = raw['kind'];
    final part = raw['part'];
    final kernelId = raw['kernelId'];
    final at = raw['at'];
    if (sessionId is! String || sessionId.isEmpty) return null;
    // 方向只认两个值：别的值会让「按方向查询」悄悄落空。
    if (role != 'user' && role != 'assistant') return null;
    if (kind is! String || kind.isEmpty) return null;
    if (part is! int || part < 0) return null;
    if (kernelId is! String || kernelId.isEmpty) return null;
    if (at is! int) return null;
    final localId = raw['localId'];
    return ChatKernelLink(
      sessionId: sessionId,
      role: role as String,
      kind: kind,
      part: part,
      kernelId: kernelId,
      localId: localId is String && localId.isNotEmpty ? localId : null,
      batchId: raw['batchId'] is String ? raw['batchId'] as String : null,
      deliveryId: raw['deliveryId'] is String ? raw['deliveryId'] as String : null,
      at: at,
    );
  }
}

/// 读回关联的结果：关联 + 这次读的时候丢了多少行。
///
/// 与历史一样，坏行跳过并计数，不让一行坏数据带走整份关联；
/// 「丢了几行」是界面要说出来的事实，不是内部指标。
class ChatKernelLinkLoad {
  const ChatKernelLinkLoad({required this.links, this.dropped = 0});

  final List<ChatKernelLink> links;
  final int dropped;

  bool get isEmpty => links.isEmpty;
}

/// 按（内核会话、方向、本地编号、分段）取全部关联。
///
/// `links` 必须来自**同一角色所有者**的关联文件——关联文件与角色的
/// `history.jsonl` 同目录，所有者由文件位置限定，所以这里不再单列 owner：
/// 跨角色读错文件本身就是调用方的错误，靠文件范围隔离，而不是靠参数。
/// 结果保持原始顺序，**不取首末、不去重**，把多对多如实交回调用方。
List<ChatKernelLink> kernelLinksFor(
  List<ChatKernelLink> links, {
  required String sessionId,
  required String role,
  required String localId,
  int? part,
}) => <ChatKernelLink>[
  for (final link in links)
    if (link.sessionId == sessionId &&
        link.role == role &&
        link.localId == localId &&
        (part == null || link.part == part))
      link,
];

/// 只有当（内核会话、方向、本地编号、分段）**恰好**命中一个内核编号时才
/// 返回它。
///
/// 冲突（同一位置两个不同编号）、重试（一条本地记录对多个编号）、
/// 分段聚合（一条本地记录对多个分段）都返回 null——不猜，也不挑首末。
ChatKernelLink? uniqueKernelLink(
  List<ChatKernelLink> links, {
  required String sessionId,
  required String role,
  required String localId,
  required int part,
}) {
  final matches = kernelLinksFor(
    links,
    sessionId: sessionId,
    role: role,
    localId: localId,
    part: part,
  );
  final ids = <String>{for (final link in matches) link.kernelId};
  return ids.length == 1 ? matches.first : null;
}

/// 结合已落盘的历史记录解析唯一内核编号。
///
/// 除了冲突与多分段，**迟到或孤立**的关联也返回 null：关联行指向的本地记录
/// 如果不在历史里（消息已被清掉、或关联先于记录落盘），就不能把编号认到
/// 另一条消息头上——宁可没有编号，也不误认。
///
/// 记录自己的会话编号可以是空：第一条用户记录在传输层绑定会话**之前**就已
/// 追加落盘，所以它常常没有会话编号。空按「未知」处理，不当成「不是这个
/// 会话」——否则首轮的用户编号永远查不出来。记录明确带着别的会话编号时才是
/// 不匹配。
ChatKernelLink? resolveKernelLink(
  List<ChatKernelLink> links,
  List<ChatHistoryRecord> records, {
  required String sessionId,
  required String role,
  required String localId,
  required int part,
}) {
  final known = records.any(
    (record) =>
        record.role == role &&
        record.localId == localId &&
        (record.sessionId == null || record.sessionId == sessionId),
  );
  if (!known) return null;
  return uniqueKernelLink(
    links,
    sessionId: sessionId,
    role: role,
    localId: localId,
    part: part,
  );
}

final _chatRecordRandom = Random.secure();

/// 新的本地记录编号：16 字节随机数的 base64url 编码。
///
/// 编号只用于本机把「本地记录」和「内核编号」对上，不参与正文、请求或导出。
/// 用随机数而不是递增计数：多角色、多进程各自发号时不会撞号。
String newChatRecordId() => base64Url.encode(
  List<int>.generate(16, (_) => _chatRecordRandom.nextInt(256)),
);
