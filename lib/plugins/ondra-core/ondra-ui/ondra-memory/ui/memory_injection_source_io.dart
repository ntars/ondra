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
/// 新格式预算行带 `session` / `persona` 标识，`inject.src` / `inject.drop`
/// 行尾追加逐条 `weight` / `via` / `score` 以及逐通道路径 `paths`、五因子
/// `fac`、注入分 `inject` 与六因子 `ifac`；旧日志没有这些字段，
/// 界面拿到原始时间线后按新/旧格式分别归属与展示（旧格式退回可见事实过滤，
/// 并明确标注没有逐条打分/路径明细）。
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
    // 文件超过读取上限时只读了尾部；即使轮数没超过 50，也要在界面说明「只读了尾部」。
    final truncated = parsed.truncated || start > 0;
    if (parsed.turns.isEmpty) {
      final note = parsed.note;
      return MemoryInjectionTimeline(
        turns: const [],
        note: note != null && note.isNotEmpty
            ? '$note 本机插件日志里没有可显示的记忆注入记录。'
            : '本机插件日志里还没有记忆注入记录（inject.*）；'
                  '内核在每轮对话装配上下文时才会写。',
        truncated: truncated,
      );
    }
    if (truncated && !parsed.truncated) {
      return MemoryInjectionTimeline(
        turns: parsed.turns,
        note: parsed.note,
        truncated: true,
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
