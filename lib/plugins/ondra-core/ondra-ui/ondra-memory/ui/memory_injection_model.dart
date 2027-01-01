import 'memory_types.dart';

/// 一条召回路径明细（来自 `paths=<channel>:<rank>:<raw>:<rrf>|...`）。
class MemoryInjectionPath {
  const MemoryInjectionPath({
    required this.channel,
    this.rank,
    this.raw,
    this.rrf,
  });

  final String channel;

  /// 通道内名次（缺失或坏值为 null）。
  final double? rank;

  /// 通道原始分（缺失或坏值为 null）。
  final double? raw;

  /// 该通道对融合分的 RRF 贡献（缺失或坏值为 null）。
  final double? rrf;
}

/// 五因子（`fac=语义,关键词,图谱,重要,新鲜`）；`semantic` / `graph` 可为 null。
class MemoryInjectionFactors {
  const MemoryInjectionFactors({
    this.semantic,
    this.keyword,
    this.graph,
    this.importance,
    this.freshness,
  });

  final double? semantic;
  final double? keyword;
  final double? graph;
  final double? importance;
  final double? freshness;

  bool get isEmpty =>
      semantic == null &&
      keyword == null &&
      graph == null &&
      importance == null &&
      freshness == null;
}

/// 六因子（`ifac=层级,匹配,衰减,冷却,情绪,语境`）。
class MemoryInjectionInjectFactors {
  const MemoryInjectionInjectFactors({
    this.wLayer,
    this.matchPath,
    this.decayShort,
    this.cooldown,
    this.mood,
    this.ctx,
  });

  final double? wLayer;
  final double? matchPath;
  final double? decayShort;
  final double? cooldown;
  final double? mood;
  final double? ctx;

  bool get isEmpty =>
      wLayer == null &&
      matchPath == null &&
      decayShort == null &&
      cooldown == null &&
      mood == null &&
      ctx == null;
}

/// 一次记忆注入里选入的一条（来自 `ondra-code.log` 的 `inject.src`）。
///
/// `id` 是内核注入账本里的条目编号：记忆事实统一是 `mem:<factId>`，
/// 到期承诺是 `promise:<id>`。只有 `mem:` 能对应到星图里的可见事实。
class MemoryInjectionEntry {
  const MemoryInjectionEntry({
    required this.id,
    required this.factId,
    required this.block,
    required this.lib,
    required this.by,
    required this.chars,
    this.weight,
    this.score,
    this.via,
    this.paths,
    this.factors,
    this.inject,
    this.injectFactors,
    this.hasScoringFields = false,
    this.hasPathDetailFields = false,
  });

  final String id;

  /// `mem:` 后面的记忆 id；`promise:` 或未知格式为 null。
  final String? factId;

  /// 注入块 id：`promises` / `pinned` / `persons` / `anniversary` /
  /// `recall` / `lessons` / `ripple` / `resurface`。
  final String block;

  /// 来源表（目前记忆事实为 `memory_fact`；旧日志可能为 `-`）。
  final String lib;

  /// 署名列（`user` / `model` / `import` / `system`；旧日志可能为空）。
  final String by;

  final int chars;

  /// 注入权重（新格式 `weight=`；旧日志缺失或坏数字为 null）。
  final double? weight;

  /// 召回排序分（新格式 `score=`；默认 RRF 模式下是融合分，`fuse=weighted`
  /// 时是加权分；旧日志缺失或坏数字为 null）。
  final double? score;

  /// 召回通道（新格式 `via=channel:channel`；`-`、缺失或坏值为 null）。
  final List<String>? via;

  /// 逐通道路径明细（新格式 `paths=`；缺失或坏值为 null）。
  final List<MemoryInjectionPath>? paths;

  /// 五因子（新格式 `fac=`；缺失或坏值为 null）。
  final MemoryInjectionFactors? factors;

  /// 注入分（新格式 `inject=`；缺失或坏数字为 null）。
  final double? inject;

  /// 六因子（新格式 `ifac=`；缺失或坏值为 null）。
  final MemoryInjectionInjectFactors? injectFactors;

  /// 日志行是否带 `weight` / `via` / `score` 任一字段。
  /// 旧日志为 false，界面必须说明「旧日志没有逐条打分」，不能伪造。
  final bool hasScoringFields;

  /// 日志行是否带 `paths` / `fac` / `inject` / `ifac` 任一字段。
  /// 旧日志为 false，界面必须说明「旧日志没有逐条打分/路径明细」，不能伪造。
  final bool hasPathDetailFields;

  String get scoringLabel => injectionScoringLabel(
    weight: weight,
    score: score,
    via: via,
    hasScoringFields: hasScoringFields,
  );

  String get pathDetailLabel => injectionPathDetailLabel(
    paths: paths,
    factors: factors,
    inject: inject,
    injectFactors: injectFactors,
    score: score,
    hasScoringFields: hasScoringFields,
    hasPathDetailFields: hasPathDetailFields,
  );
}

/// 一次记忆注入里没装入的一条（来自 `inject.drop`）。
class MemoryInjectionDrop {
  const MemoryInjectionDrop({
    required this.id,
    required this.factId,
    required this.block,
    required this.chars,
    required this.reason,
    this.weight,
    this.score,
    this.via,
    this.paths,
    this.factors,
    this.inject,
    this.injectFactors,
    this.hasScoringFields = false,
    this.hasPathDetailFields = false,
  });

  final String id;
  final String? factId;
  final String block;
  final int chars;
  final String reason;

  /// 注入权重（新格式 `weight=`；旧日志缺失或坏数字为 null）。
  final double? weight;

  /// 召回排序分（新格式 `score=`；旧日志缺失或坏数字为 null）。
  final double? score;

  /// 召回通道（新格式 `via=channel:channel`；缺失或坏值为 null）。
  final List<String>? via;

  /// 逐通道路径明细（新格式 `paths=`；缺失或坏值为 null）。
  final List<MemoryInjectionPath>? paths;

  /// 五因子（新格式 `fac=`；缺失或坏值为 null）。
  final MemoryInjectionFactors? factors;

  /// 注入分（新格式 `inject=`；缺失或坏数字为 null）。
  final double? inject;

  /// 六因子（新格式 `ifac=`；缺失或坏值为 null）。
  final MemoryInjectionInjectFactors? injectFactors;

  /// 日志行是否带 `weight` / `via` / `score` 任一字段。
  final bool hasScoringFields;

  /// 日志行是否带 `paths` / `fac` / `inject` / `ifac` 任一字段。
  final bool hasPathDetailFields;

  String get scoringLabel => injectionScoringLabel(
    weight: weight,
    score: score,
    via: via,
    hasScoringFields: hasScoringFields,
  );

  String get pathDetailLabel => injectionPathDetailLabel(
    paths: paths,
    factors: factors,
    inject: inject,
    injectFactors: injectFactors,
    score: score,
    hasScoringFields: hasScoringFields,
    hasPathDetailFields: hasPathDetailFields,
  );
}

/// 注入块的一段汇总（来自 `inject.seg`）。
class MemoryInjectionSegment {
  const MemoryInjectionSegment({
    required this.id,
    required this.items,
    required this.chars,
    required this.dropped,
    required this.core,
  });

  final String id;
  final int items;
  final int chars;
  final int dropped;
  final bool core;
}

/// 一轮对话的一次注入装箱（以 `inject.budget` 行开始，后续 seg/drop/src 归入它）。
class MemoryInjectionTurn {
  const MemoryInjectionTurn({
    required this.at,
    required this.budgetChars,
    required this.usedChars,
    required this.entries,
    required this.dropped,
    required this.overBudget,
    required this.segments,
    required this.sources,
    required this.drops,
    this.sessionId,
    this.personaId,
    this.hasAttributionFields = false,
  });

  final DateTime? at;
  final int budgetChars;
  final int usedChars;

  /// 该轮注入时的会话/角色标识（新格式预算行里的 `session=` / `persona=`）。
  /// 空值表示内核当时拿不到，值为 null 且 [hasAttributionFields] 为 false 表示旧日志没有字段。
  final String? sessionId;
  final String? personaId;

  /// 预算行是否带有 `session=` 或 `persona=` 字段。旧日志没有这两个字段，
  /// 不能声称能严格按角色/会话归属。
  final bool hasAttributionFields;

  bool get attributed =>
      hasAttributionFields && sessionId != null && personaId != null;

  /// 日志记账的选入条数（含当前角色不可见的条目）。
  final int entries;
  final int dropped;
  final bool overBudget;
  final List<MemoryInjectionSegment> segments;
  final List<MemoryInjectionEntry> sources;
  final List<MemoryInjectionDrop> drops;
}

/// 解析 `ondra-code.log` 得到的原始时间线（尚未按角色过滤）。
class MemoryInjectionTimeline {
  const MemoryInjectionTimeline({
    required this.turns,
    this.note,
    this.truncated = false,
  });

  /// 最新的在前。
  final List<MemoryInjectionTurn> turns;
  final String? note;

  /// 文件里超过显示上限，较早的记录没有读入。
  final bool truncated;
}

/// 按当前星图可见事实过滤后的注入条目。
class MemoryInjectionSelected {
  const MemoryInjectionSelected({required this.entry, required this.fact});
  final MemoryInjectionEntry entry;
  final MemoryRecord fact;
}

class MemoryInjectionIgnored {
  const MemoryInjectionIgnored({required this.drop, required this.fact});
  final MemoryInjectionDrop drop;
  final MemoryRecord fact;
}

/// 一轮注入里能对应当前角色可见事实的部分。
class MemoryInjectionTurnView {
  const MemoryInjectionTurnView({
    required this.turn,
    required this.selected,
    required this.dropped,
    required this.hiddenSelected,
    required this.hiddenDropped,
  });

  final MemoryInjectionTurn turn;
  final List<MemoryInjectionSelected> selected;
  final List<MemoryInjectionIgnored> dropped;

  /// 当前角色星图里找不到的条目数（已归档/删除/超出 64 条/其他角色），
  /// 界面只显示数量，不展开正文。
  final int hiddenSelected;
  final int hiddenDropped;
}

class MemoryInjectionTimelineView {
  const MemoryInjectionTimelineView({
    required this.turns,
    required this.hiddenTurns,
    required this.hiddenItems,
    this.legacyTurns = 0,
    this.hiddenOtherPersona = 0,
    this.hiddenOtherSession = 0,
    this.unattributedTurns = 0,
    this.sessionUnfiltered = false,
    this.note,
    this.truncated = false,
  });

  final List<MemoryInjectionTurnView> turns;

  /// 旧格式日志里、因为没有任何一条能对应当前角色可见记忆而隐藏的轮次数。
  final int hiddenTurns;

  /// 已展示轮次里被隐藏的条目总数（含选入与未装入）。
  final int hiddenItems;

  /// 已展示的旧格式（无 session/persona 字段）轮次数：只能按可见记忆降级归属。
  final int legacyTurns;

  /// 新格式日志里因角色不匹配（或当前角色未就绪）而隐藏的轮次数。
  final int hiddenOtherPersona;

  /// 新格式日志里因会话不匹配而隐藏的同角色轮次数。
  final int hiddenOtherSession;

  /// 新格式日志带了字段但 session/persona 值为缺失（`-`）的轮次数，无法严格归属。
  final int unattributedTurns;

  /// 当前会话未知时，按角色过滤展示新格式轮次（未按会话收窄）。
  final bool sessionUnfiltered;

  final String? note;
  final bool truncated;
}

String injectionBlockLabel(String id) => switch (id) {
  'promises' => '说好的事',
  'pinned' => '不能忘的',
  'persons' => '我认识的人',
  'anniversary' => '那年今日',
  'recall' => '这会儿想起来的',
  'lessons' => '记下的道理',
  'ripple' => '顺着话头想起来的',
  'resurface' => '今天想起来的',
  '' => '未知注入块',
  _ => id,
};

String injectionDropReasonLabel(String reason) => switch (reason) {
  'over-budget' => '超出注入预算',
  'block-cap' => '超过单块条数上限',
  'pool-denied' => '记忆池不允许注入',
  '' => '日志未写明原因',
  _ => reason,
};

String injectionLibLabel(String lib) => switch (lib) {
  'memory_fact' => '记忆事实',
  '' || '-' => '日志未标注',
  _ => lib,
};

String injectionByLabel(String by) => switch (by) {
  'user' => '你',
  'model' => '角色',
  'import' => '导入',
  'system' => '系统',
  '' || '-' => '日志未标注',
  _ => by,
};

/// 权重/分数的展示文本：整数不带小数点，非整数最多保留 6 位小数并去掉尾零；
/// 缺失或非有限值明确写「未记录」，不编造。
String injectionNumberLabel(double? value) {
  if (value == null || !value.isFinite) return '未记录';
  if (value == value.roundToDouble()) return value.toInt().toString();
  final fixed = value
      .toStringAsFixed(6)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return fixed.isEmpty ? '0' : fixed;
}

/// 一条注入记录的打分/召回路径说明。
///
/// 旧日志（没有 `weight` / `via` / `score` 字段）明确返回「旧日志没有逐条打分」，
/// 不用 0 或假路径填充；新格式里非召回条目的 `via=- score=-` 显示「无召回路径」。
String injectionScoringLabel({
  required double? weight,
  required double? score,
  required List<String>? via,
  required bool hasScoringFields,
}) {
  if (!hasScoringFields) return '旧日志没有逐条打分';
  if (weight == null && via == null && score == null) {
    return '旧日志没有逐条打分';
  }
  final parts = <String>[
    weight == null ? '权重缺失' : '权重 ${injectionNumberLabel(weight)}',
  ];
  if (via != null && via.isNotEmpty) {
    parts.add('召回路径 ${via.join(' → ')}');
    parts.add(score == null ? '融合分未记录' : '融合分 ${injectionNumberLabel(score)}');
  } else if (score != null) {
    parts.add('召回路径未记录');
    parts.add('融合分 ${injectionNumberLabel(score)}');
  } else {
    parts.add('无召回路径');
  }
  return parts.join(' · ');
}

/// 一条注入记录的逐通道/因子明细说明。
///
/// 旧日志或新字段全部缺失时明确返回「旧日志没有逐条打分/路径明细」，
/// 不用 0 或假路径填充；新格式逐项列出路径 rank/raw/rrf、五因子、融合分、
/// 注入分与六因子，缺失的单项写「未记录」。
String injectionPathDetailLabel({
  required List<MemoryInjectionPath>? paths,
  required MemoryInjectionFactors? factors,
  required double? inject,
  required MemoryInjectionInjectFactors? injectFactors,
  required double? score,
  required bool hasScoringFields,
  required bool hasPathDetailFields,
}) {
  final hasPaths = paths != null && paths.isNotEmpty;
  final hasFactors = factors != null && !factors.isEmpty;
  final hasInject = inject != null;
  final hasInjectFactors = injectFactors != null && !injectFactors.isEmpty;
  if (!hasScoringFields && !hasPathDetailFields) {
    return '旧日志没有逐条打分/路径明细';
  }
  if (!hasPaths && !hasFactors && !hasInject && !hasInjectFactors) {
    return '旧日志没有逐条打分/路径明细';
  }
  final pathText = hasPaths
      ? '路径 ${paths.map((path) => '${path.channel} #${injectionNumberLabel(path.rank)}'
            ' raw ${injectionNumberLabel(path.raw)}'
            ' rrf ${injectionNumberLabel(path.rrf)}').join(' | ')}'
      : '路径明细未记录';
  final factorText = hasFactors
      ? '五因子 语义 ${injectionNumberLabel(factors.semantic)}'
            ' · 关键词 ${injectionNumberLabel(factors.keyword)}'
            ' · 图谱 ${injectionNumberLabel(factors.graph)}'
            ' · 重要 ${injectionNumberLabel(factors.importance)}'
            ' · 新鲜 ${injectionNumberLabel(factors.freshness)}'
      : '五因子未记录';
  final injectFactorText = hasInjectFactors
      ? '六因子 层级 ${injectionNumberLabel(injectFactors.wLayer)}'
            ' · 匹配 ${injectionNumberLabel(injectFactors.matchPath)}'
            ' · 衰减 ${injectionNumberLabel(injectFactors.decayShort)}'
            ' · 冷却 ${injectionNumberLabel(injectFactors.cooldown)}'
            ' · 情绪 ${injectionNumberLabel(injectFactors.mood)}'
            ' · 语境 ${injectionNumberLabel(injectFactors.ctx)}'
      : '六因子未记录';
  return '$pathText · $factorText'
      ' · 融合分 ${injectionNumberLabel(score)}'
      ' · 注入分 ${injectionNumberLabel(inject)}'
      ' · $injectFactorText';
}

String? _factIdOf(String raw) {
  if (!raw.startsWith('mem:')) return null;
  final id = raw.substring(4).trim();
  return id.isEmpty ? null : id;
}

/// 把原始注入账本按当前星图可见记忆过滤。日志本身不含角色/会话编号，
/// 所以只展示能落到 [snapshot] 可见事实上的条目：其他角色的私密记忆、
/// 已归档/删除或超出星图 64 条的事实都只计数、不展开。
MemoryInjectionTimelineView projectInjectionTimeline(
  MemoryInjectionTimeline timeline,
  MemorySnapshot snapshot, {
  String? personaId,
  String? sessionId,
}) {
  final facts = <String, MemoryRecord>{
    for (final fact in snapshot.facts) fact.id: fact,
  };
  final currentPersona = personaId?.trim() ?? '';
  final currentSession = sessionId?.trim() ?? '';
  final turns = <MemoryInjectionTurnView>[];
  var hiddenTurns = 0;
  var hiddenItems = 0;
  var legacyTurns = 0;
  var hiddenOtherPersona = 0;
  var hiddenOtherSession = 0;
  var unattributedTurns = 0;
  var sessionUnfiltered = false;
  for (final turn in timeline.turns) {
    final tagged = turn.hasAttributionFields;
    if (tagged) {
      if (turn.personaId == null || turn.sessionId == null) {
        unattributedTurns += 1;
        continue;
      }
      if (currentPersona.isEmpty || turn.personaId != currentPersona) {
        hiddenOtherPersona += 1;
        continue;
      }
      if (currentSession.isNotEmpty) {
        if (turn.sessionId != currentSession) {
          hiddenOtherSession += 1;
          continue;
        }
      } else {
        sessionUnfiltered = true;
      }
    }
    final selected = <MemoryInjectionSelected>[];
    final dropped = <MemoryInjectionIgnored>[];
    var hiddenSelected = 0;
    var hiddenDropped = 0;
    for (final entry in turn.sources) {
      final id = entry.factId;
      final fact = id == null ? null : facts[id];
      if (fact == null) {
        hiddenSelected += 1;
      } else {
        selected.add(MemoryInjectionSelected(entry: entry, fact: fact));
      }
    }
    for (final drop in turn.drops) {
      final id = drop.factId;
      final fact = id == null ? null : facts[id];
      if (fact == null) {
        hiddenDropped += 1;
      } else {
        dropped.add(MemoryInjectionIgnored(drop: drop, fact: fact));
      }
    }
    // 旧格式没有归属字段，只能退回「当前可见记忆」过滤；一条都对不上就隐藏。
    // 新格式已严格对上角色/会话，即使条目暂不在星图快照里也保留这一轮并显示计数。
    if (!tagged && selected.isEmpty && dropped.isEmpty) {
      hiddenTurns += 1;
      continue;
    }
    if (!tagged) legacyTurns += 1;
    hiddenItems += hiddenSelected + hiddenDropped;
    turns.add(
      MemoryInjectionTurnView(
        turn: turn,
        selected: selected,
        dropped: dropped,
        hiddenSelected: hiddenSelected,
        hiddenDropped: hiddenDropped,
      ),
    );
  }
  return MemoryInjectionTimelineView(
    turns: turns,
    hiddenTurns: hiddenTurns,
    hiddenItems: hiddenItems,
    legacyTurns: legacyTurns,
    hiddenOtherPersona: hiddenOtherPersona,
    hiddenOtherSession: hiddenOtherSession,
    unattributedTurns: unattributedTurns,
    sessionUnfiltered: sessionUnfiltered,
    note: timeline.note,
    truncated: timeline.truncated,
  );
}

String? _attributionValue(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty || value == '-') return null;
  return value;
}

double? _numberValue(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty || value == '-') return null;
  final parsed = double.tryParse(value);
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}

List<String>? _viaValue(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty || value == '-') return null;
  final channels = <String>[];
  for (final part in value.split(':')) {
    final channel = part.trim();
    if (channel.isNotEmpty && !channels.contains(channel)) {
      channels.add(channel);
    }
  }
  return channels.isEmpty ? null : List.unmodifiable(channels);
}

List<MemoryInjectionPath>? _pathsValue(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty || value == '-') return null;
  final paths = <MemoryInjectionPath>[];
  final channels = <String>{};
  for (final entry in value.split('|')) {
    if (paths.length >= 8) break;
    final parts = entry.trim().split(':');
    final channel = parts.isEmpty ? '' : parts.first.trim();
    if (channel.isEmpty || !channels.add(channel)) continue;
    paths.add(
      MemoryInjectionPath(
        channel: channel,
        rank: parts.length > 1 ? _numberValue(parts[1]) : null,
        raw: parts.length > 2 ? _numberValue(parts[2]) : null,
        rrf: parts.length > 3 ? _numberValue(parts[3]) : null,
      ),
    );
  }
  return paths.isEmpty ? null : List.unmodifiable(paths);
}

MemoryInjectionFactors? _factorsValue(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty || value == '-') return null;
  final parts = value.split(',');
  final factors = MemoryInjectionFactors(
    semantic: _numberValue(parts.isNotEmpty ? parts[0] : null),
    keyword: _numberValue(parts.length > 1 ? parts[1] : null),
    graph: _numberValue(parts.length > 2 ? parts[2] : null),
    importance: _numberValue(parts.length > 3 ? parts[3] : null),
    freshness: _numberValue(parts.length > 4 ? parts[4] : null),
  );
  return factors.isEmpty ? null : factors;
}

MemoryInjectionInjectFactors? _injectFactorsValue(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty || value == '-') return null;
  final parts = value.split(',');
  final factors = MemoryInjectionInjectFactors(
    wLayer: _numberValue(parts.isNotEmpty ? parts[0] : null),
    matchPath: _numberValue(parts.length > 1 ? parts[1] : null),
    decayShort: _numberValue(parts.length > 2 ? parts[2] : null),
    cooldown: _numberValue(parts.length > 3 ? parts[3] : null),
    mood: _numberValue(parts.length > 4 ? parts[4] : null),
    ctx: _numberValue(parts.length > 5 ? parts[5] : null),
  );
  return factors.isEmpty ? null : factors;
}

bool _hasPathDetailFields(Map<String, String> fields) =>
    fields.containsKey('paths') ||
    fields.containsKey('fac') ||
    fields.containsKey('inject') ||
    fields.containsKey('ifac');

// ── 日志解析 ────────────────────────────────────────────────────────────

final RegExp _isoStamp = RegExp(
  r'^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2}:\d{2})(?:\.\d+)?\s+(.*)$',
);
final RegExp _bracketStamp = RegExp(
  r'^\[(\d{4}-\d{2}-\d{2})[ T](\d{2}:\d{2}:\d{2})[^\]]*\]\s*(.*)$',
);
final RegExp _level = RegExp(
  r'^(INFO|WARN|WARNING|ERROR|DEBUG|TRACE)\b\s*(.*)$',
);
final RegExp _tag = RegExp(r'^\[([^\]]+)\]\s*(.*)$');
final RegExp _kv = RegExp(r'([A-Za-z_][A-Za-z0-9_]*)=([^\s]+)');

Map<String, String> _fields(String text) => {
  for (final match in _kv.allMatches(text)) match.group(1)!: match.group(2)!,
};

/// 解析插件日志里的 `inject.*` 记账行。只认这些结构化行，其它日志忽略；
/// 坏行跳过并记一条可读说明，不把整份时间线判成空。
MemoryInjectionTimeline parseInjectionLogLines(
  List<String> lines, {
  int maxTurns = 50,
}) {
  final turns = <MemoryInjectionTurn>[];
  final segments = <MemoryInjectionSegment>[];
  final sources = <MemoryInjectionEntry>[];
  final drops = <MemoryInjectionDrop>[];

  DateTime? lastAt;
  MemoryInjectionTurn? current;
  var malformed = 0;
  var orphan = 0;

  void flush() {
    final turn = current;
    if (turn == null) return;
    turns.add(
      MemoryInjectionTurn(
        at: turn.at,
        budgetChars: turn.budgetChars,
        usedChars: turn.usedChars,
        entries: turn.entries,
        dropped: turn.dropped,
        overBudget: turn.overBudget,
        segments: List.unmodifiable(segments),
        sources: List.unmodifiable(sources),
        drops: List.unmodifiable(drops),
        sessionId: turn.sessionId,
        personaId: turn.personaId,
        hasAttributionFields: turn.hasAttributionFields,
      ),
    );
    current = null;
    segments.clear();
    sources.clear();
    drops.clear();
  }

  for (final raw in lines) {
    final line = raw.trimRight();
    if (line.trim().isEmpty) continue;
    var rest = line;
    DateTime? at = lastAt;
    final stampMatch =
        _isoStamp.firstMatch(line) ?? _bracketStamp.firstMatch(line);
    if (stampMatch != null) {
      final parsed = DateTime.tryParse(
        '${stampMatch.group(1)} ${stampMatch.group(2)}',
      );
      if (parsed != null) {
        at = parsed;
        lastAt = parsed;
      }
      rest = stampMatch.group(3)?.trim() ?? '';
    }
    final levelMatch = _level.firstMatch(rest);
    if (levelMatch != null) rest = levelMatch.group(2)?.trim() ?? '';
    final tagMatch = _tag.firstMatch(rest);
    if (tagMatch != null) rest = tagMatch.group(2)?.trim() ?? '';
    if (!rest.startsWith('inject.')) continue;

    if (rest.startsWith('inject.budget=')) {
      final f = _fields(rest);
      final budget = int.tryParse(f['budget'] ?? '');
      final entries = int.tryParse(f['entries'] ?? '');
      final chars = int.tryParse(f['chars'] ?? '');
      final dropped = int.tryParse(f['dropped'] ?? '');
      if (budget == null ||
          entries == null ||
          chars == null ||
          dropped == null) {
        // 坏预算行本身是新一轮的开头：先把上一轮收口，否则后面属于这一轮的
        // 明细会被并进上一轮（脏数据），而这一轮的明细应计为缺预算行的孤儿。
        flush();
        malformed += 1;
        continue;
      }
      flush();
      final over = (f['over'] ?? '').toLowerCase();
      final tagged = f.containsKey('session') || f.containsKey('persona');
      current = MemoryInjectionTurn(
        at: at,
        budgetChars: budget,
        usedChars: chars,
        entries: entries,
        dropped: dropped,
        overBudget: over == 'yes' || over == 'true' || over == '1',
        segments: const [],
        sources: const [],
        drops: const [],
        sessionId: tagged ? _attributionValue(f['session']) : null,
        personaId: tagged ? _attributionValue(f['persona']) : null,
        hasAttributionFields: tagged,
      );
      continue;
    }
    if (current == null) {
      // 日志尾部截断时可能只剩下 seg/src/drop，缺预算行；只计数，不拼假轮次。
      orphan += 1;
      continue;
    }
    if (rest.startsWith('inject.seg ')) {
      final f = _fields(rest);
      final id = f['id'] ?? '';
      final items = int.tryParse(f['items'] ?? '');
      final chars = int.tryParse(f['chars'] ?? '');
      final dropped = int.tryParse(f['dropped'] ?? '');
      if (id.isEmpty || items == null || chars == null || dropped == null) {
        malformed += 1;
        continue;
      }
      final core = (f['core'] ?? '').toLowerCase();
      segments.add(
        MemoryInjectionSegment(
          id: id,
          items: items,
          chars: chars,
          dropped: dropped,
          core: core == 'yes' || core == 'true' || core == '1',
        ),
      );
      continue;
    }
    if (rest.startsWith('inject.src ')) {
      final f = _fields(rest);
      final id = f['id'] ?? '';
      final block = f['block'] ?? '';
      final chars = int.tryParse(f['chars'] ?? '');
      if (id.isEmpty || block.isEmpty || chars == null) {
        malformed += 1;
        continue;
      }
      final hasScoringFields =
          f.containsKey('weight') ||
          f.containsKey('via') ||
          f.containsKey('score');
      sources.add(
        MemoryInjectionEntry(
          id: id,
          factId: _factIdOf(id),
          block: block,
          lib: f['lib'] ?? '',
          by: f['by'] ?? '',
          chars: chars,
          weight: _numberValue(f['weight']),
          score: _numberValue(f['score']),
          via: _viaValue(f['via']),
          paths: _pathsValue(f['paths']),
          factors: _factorsValue(f['fac']),
          inject: _numberValue(f['inject']),
          injectFactors: _injectFactorsValue(f['ifac']),
          hasScoringFields: hasScoringFields,
          hasPathDetailFields: _hasPathDetailFields(f),
        ),
      );
      continue;
    }
    if (rest.startsWith('inject.drop ')) {
      final f = _fields(rest);
      final id = f['id'] ?? '';
      final block = f['block'] ?? '';
      final chars = int.tryParse(f['chars'] ?? '');
      final reason = f['reason'] ?? '';
      if (id.isEmpty || block.isEmpty || chars == null || reason.isEmpty) {
        malformed += 1;
        continue;
      }
      final hasScoringFields =
          f.containsKey('weight') ||
          f.containsKey('via') ||
          f.containsKey('score');
      drops.add(
        MemoryInjectionDrop(
          id: id,
          factId: _factIdOf(id),
          block: block,
          chars: chars,
          reason: reason,
          weight: _numberValue(f['weight']),
          score: _numberValue(f['score']),
          via: _viaValue(f['via']),
          paths: _pathsValue(f['paths']),
          factors: _factorsValue(f['fac']),
          inject: _numberValue(f['inject']),
          injectFactors: _injectFactorsValue(f['ifac']),
          hasScoringFields: hasScoringFields,
          hasPathDetailFields: _hasPathDetailFields(f),
        ),
      );
      continue;
    }
  }
  flush();

  var truncated = false;
  var kept = turns;
  if (kept.length > maxTurns) {
    kept = kept.sublist(kept.length - maxTurns);
    truncated = true;
  }
  final notes = <String>[];
  if (malformed > 0) notes.add('日志里有 $malformed 行注入记账无法解析，已跳过。');
  if (orphan > 0) {
    notes.add('日志尾部有 $orphan 行明细没有对应的预算行（可能被轮转截断），已跳过。');
  }
  return MemoryInjectionTimeline(
    turns: List.unmodifiable(kept.reversed),
    note: notes.isEmpty ? null : notes.join(' '),
    truncated: truncated,
  );
}
