import 'dart:convert';
import 'dart:io';

import '../../../../../app/home_dir.dart';
import 'chat_history.dart';

/// 历史正文路径 → 关联旁挂路径（`history.jsonl` → `history.links.jsonl`）。
///
/// 与 [JsonlChatHistoryStore.linkPath] 同一口径，迁移旧目录时复用同一条规则，
/// 避免两处各写一遍导致旁挂名字漂移。
String chatHistoryLinkPath(String historyPath) {
  const suffix = '.jsonl';
  if (historyPath.toLowerCase().endsWith(suffix)) {
    return '${historyPath.substring(0, historyPath.length - suffix.length)}'
        '.links$suffix';
  }
  return '$historyPath.links';
}

/// 落盘的历史：`<数据目录>/chat/history.jsonl`。
///
/// 三条纪律：
/// 1. **追加写**，不整份重写（聊天是持续的，整份重写在几百轮之后变成每次说话
///    都重写 1 MB）。
/// 2. 单行失败不影响其它行；读的时候坏行跳过并计数，不静默吞掉。
/// 3. 超过 [maxRecords] 条时**整份重写**一次（压缩）。压缩单独用临时文件 +
///    rename，写坏时旧文件还在。
class JsonlChatHistoryStore implements ChatHistoryStore {
  JsonlChatHistoryStore({String? path, this.maxRecords = 2000})
    : _pathOverride = path;

  /// 测试与嵌入式场景直接给路径；生产不传，走数据目录。
  final String? _pathOverride;

  final int maxRecords;

  String get path =>
      _pathOverride ??
      '$ondraUserDataRoot${Platform.pathSeparator}chat'
          '${Platform.pathSeparator}history.jsonl';

  File get _file => File(path);

  /// 「本地记录 ↔ 内核编号」关联文件：与历史**同目录**的旁挂。
  ///
  /// 单独一个文件而不是写进 `history.jsonl` 的每一行，是因为回执在乐观写入
  /// **之后**才到——写回原行会破坏追加写纪律。旁挂让历史保持只追加，
  /// 关联自己也是只追加。它随相应历史同范围清空、备份、迁移与恢复。
  ///
  /// 文件名沿用历史自己的 `.jsonl` 后缀（`history.jsonl` → `history.links.jsonl`），
  /// 因为备份与迁移按扩展名白名单收集用户数据：同后缀就能被同一套范围自动
  /// 带走，不必改动备份白名单。
  String get linkPath => chatHistoryLinkPath(path);

  File get _linkFile => File(linkPath);

  static ChatKernelLinkLoad _decodeLinks(List<String> lines) {
    final links = <ChatKernelLink>[];
    var dropped = 0;
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      Object? decoded;
      try {
        decoded = jsonDecode(line);
      } catch (_) {
        dropped += 1;
        continue;
      }
      final link = ChatKernelLink.fromJson(decoded);
      if (link == null) {
        dropped += 1;
        continue;
      }
      links.add(link);
    }
    return ChatKernelLinkLoad(links: links, dropped: dropped);
  }

  @override
  Future<ChatHistoryLoad> load() async {
    try {
      if (!_file.existsSync()) {
        return const ChatHistoryLoad(records: []);
      }
      final text = await _file.readAsString();
      final records = <ChatHistoryRecord>[];
      var dropped = 0;
      for (final line in const LineSplitter().convert(text)) {
        if (line.trim().isEmpty) continue;
        Object? decoded;
        try {
          decoded = jsonDecode(line);
        } catch (_) {
          dropped += 1;
          continue;
        }
        final record = ChatHistoryRecord.fromJson(decoded);
        if (record == null) {
          dropped += 1;
          continue;
        }
        records.add(record);
      }
      return ChatHistoryLoad(records: records, dropped: dropped);
    } catch (_) {
      // 读不出来按「没有历史」处理，但要让人看见：返回空且带 dropped 不好表达，
      // 所以这里让调用方知道读失败——用一条 system 记录不合适，直接返回空。
      return const ChatHistoryLoad(records: []);
    }
  }

  @override
  Future<void> append(List<ChatHistoryRecord> records) =>
      _pending = _pending.then((_) => _append(records));

  Future<void> _pending = Future.value();

  @override
  Future<ChatKernelLinkLoad> loadKernelLinks() async {
    try {
      if (!_linkFile.existsSync()) {
        // 文件不存在或不是普通文件：旧存档没有它，读回空，不抛错。
        return const ChatKernelLinkLoad(links: []);
      }
      final text = await _linkFile.readAsString();
      return _decodeLinks(const LineSplitter().convert(text));
    } catch (_) {
      return const ChatKernelLinkLoad(links: []);
    }
  }

  @override
  Future<void> appendKernelLinks(List<ChatKernelLink> links) =>
      _pending = _pending.then((_) => _appendLinks(links));

  Future<void> _appendLinks(List<ChatKernelLink> links) async {
    if (links.isEmpty) return;
    try {
      final file = _linkFile;
      await file.parent.create(recursive: true);
      final buffer = StringBuffer();
      for (final link in links) {
        // 单条一行：换行会把 JSONL 撕成两条坏数据。
        buffer.writeln(jsonEncode(link.toJson()));
      }
      await file.writeAsString(
        buffer.toString(),
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // 关联是附加物，写不进去不该打断聊天。
    }
  }

  Future<void> _append(List<ChatHistoryRecord> records) async {
    if (records.isEmpty) return;
    try {
      await _file.parent.create(recursive: true);
      final buffer = StringBuffer();
      for (final record in records) {
        // 单条一行：换行会把 JSONL 撕成两条坏数据。
        buffer.writeln(jsonEncode(record.toJson()));
      }
      await _file.writeAsString(
        buffer.toString(),
        mode: FileMode.append,
        flush: true,
      );
      await _compactIfNeeded();
    } catch (_) {
      // 写不进去（磁盘满、权限）不该打断聊天。历史是附加物，不是功能前置条件。
    }
  }

  @override
  Future<void> clear() => _pending = _pending.then((_) => _clear());

  Future<void> _clear() async {
    // 关联文件随相应历史同范围清空：清掉历史却留下编号，重开后会指向
    // 不存在的消息，比没有编号更糟。
    try {
      if (_linkFile.existsSync()) await _linkFile.delete();
    } catch (_) {}
    try {
      if (_file.existsSync()) await _file.delete();
    } catch (_) {}
  }

  /// 超过上限就整份重写，只留最近 [maxRecords] 条。
  Future<void> _compactIfNeeded() async {
    final loaded = await load();
    if (loaded.records.length <= maxRecords) return;
    final kept = loaded.records.sublist(loaded.records.length - maxRecords);
    final temp = File('$path.tmp');
    final buffer = StringBuffer();
    for (final record in kept) {
      buffer.writeln(jsonEncode(record.toJson()));
    }
    await temp.writeAsString(buffer.toString(), flush: true);
    // 回验：写坏的压缩结果比不压缩糟得多——那会把历史整段丢掉。
    final check = await temp.readAsString();
    final count = const LineSplitter()
        .convert(check)
        .where((line) => line.trim().isNotEmpty)
        .length;
    if (count != kept.length) {
      await temp.delete();
      return;
    }
    await temp.rename(path);
  }
}

/// 桌面：落盘。
ChatHistoryStore createChatHistoryStore() => JsonlChatHistoryStore();
