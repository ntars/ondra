import 'dart:convert';
import 'dart:io';

import '../../../../../app/home_dir.dart';
import 'memory_injection_model.dart';

const int _maxBytes = 512 * 1024;
const int _maxTurns = 50;

/// 读本机插件日志（`~/.ondra/logs/ondra-code.log`）尾部的注入记账。
///
/// 内核的 `ondra-prompt-inject` 每轮装箱后会写四类结构化行：
/// `inject.budget` / `inject.seg` / `inject.drop` / `inject.src`。
/// 这份日志不含角色或会话编号；界面拿到原始时间线后再按当前星图可见事实过滤。
Future<MemoryInjectionTimeline> loadMemoryInjectionLog({
  String? logPath,
  int maxTurns = _maxTurns,
}) async {
  final file = File(logPath ?? '$ondraUserHome/.ondra/logs/ondra-code.log');
  if (!file.existsSync()) {
    return const MemoryInjectionTimeline(
      turns: [],
      note:
          '还没有本机插件日志（ondra-code.log）；聊过一轮后内核会把记忆注入记账写在这里。',
    );
  }
  try {
    final length = await file.length();
    if (length == 0) {
      return const MemoryInjectionTimeline(
        turns: [],
        note: '插件日志还是空的；聊过一轮后这里会出现每轮选入/未装入的记忆。',
      );
    }
    final start = length > _maxBytes ? length - _maxBytes : 0;
    final raf = await file.open();
    String text;
    try {
      await raf.setPosition(start);
      final bytes = await raf.read(length - start);
      text = utf8.decode(bytes, allowMalformed: true);
    } finally {
      await raf.close();
    }
    final lines = text.split('\n');
    // 截断处的一行可能断在中间；丢掉它，避免把半条 id 当真的。
    if (start > 0 && lines.isNotEmpty) lines.removeAt(0);
    final parsed = parseInjectionLogLines(lines, maxTurns: maxTurns);
    if (parsed.turns.isEmpty) {
      final note = parsed.note;
      return MemoryInjectionTimeline(
        turns: const [],
        note: note != null && note.isNotEmpty
            ? '$note 本机插件日志里没有可显示的记忆注入记录。'
            : '本机插件日志里还没有记忆注入记录（inject.*）；'
                  '内核在每轮对话装配上下文时才会写。',
        truncated: parsed.truncated,
      );
    }
    return parsed;
  } on FileSystemException catch (error) {
    return MemoryInjectionTimeline(
      turns: const [],
      note: '读不到插件日志：${error.message}',
    );
  } on Object catch (error) {
    return MemoryInjectionTimeline(
      turns: const [],
      note: '解析插件日志失败：$error',
    );
  }
}
