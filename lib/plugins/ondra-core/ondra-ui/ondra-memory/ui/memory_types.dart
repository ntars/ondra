/// 一条事实的原始投影。
///
/// 字段名与 `memory_fact` 表一一对应，只取画图和详情条要用的那些——
/// 界面不替库改数据结构（`strength` 那种派生值在布局层算）。
class MemoryRecord {
  const MemoryRecord({
    required this.id,
    required this.category,
    required this.text,
    required this.salience,
    required this.createdAt,
    this.lastHitAt,
    this.hits = 0,
    this.timesSaid = 0,
    this.revisions = 0,
    this.by = '',
  });

  final String id;

  /// `person` / `preference` / `event` / `self` / `misc`。
  final String category;

  /// 事实原文，以句号结尾，例如「小林喜欢克制的设计。」。
  final String text;

  /// 0–100，内核算出来的显著度。
  final double salience;

  final DateTime? createdAt;
  final DateTime? lastHitAt;

  /// 被回想的次数（`memory_fact.hits`）。0 是真实的新记忆读数。
  final int hits;

  /// 被提起的次数（`memory_fact.times_said`）。
  final int timesSaid;

  /// 修订次数（`memory_fact.revisions`）；版本链另由历史查询读取。
  final int revisions;

  /// 最初署名：`user` / `model` / `import` / `system`（旧库可能为空）。
  final String by;
}

/// 一条关联：从哪条事实到哪条，权重 0–1。
class MemoryLinkRecord {
  const MemoryLinkRecord({
    required this.from,
    required this.to,
    required this.weight,
    this.relation = '',
    this.hits = 0,
    this.approved = false,
    this.surreal = false,
    this.createdAt,
    this.lastFiredAt,
  });

  final String from;
  final String to;
  final double weight;

  /// 关联类型（`same_topic` / `cooccur` / `surreal` / `continuation` / `approved`）。
  /// 旧库或旧视图可能没有这一列，留空，界面显示为「关联」。
  final String relation;

  /// 这条关联被命中/加固的次数。
  final int hits;

  /// 是否人工保留（剪枝豁免）。
  final bool approved;

  /// 是否荒诞联想（不进检索）。
  final bool surreal;

  final DateTime? createdAt;
  final DateTime? lastFiredAt;
}

/// 一次读取的结果。
///
/// [note] 非空表示「这次为什么没有数据」——库不存在、sqlite3 不在、
/// 查询报错都写这里。界面用它区分「还没有记忆」与「读不到记忆」，
/// 这两种空态给用户的信息完全不同。
class MemorySnapshot {
  const MemorySnapshot({required this.facts, required this.links, this.note});

  final List<MemoryRecord> facts;
  final List<MemoryLinkRecord> links;
  final String? note;

  bool get isEmpty => facts.isEmpty;
}

class MemoryVersion {
  const MemoryVersion({
    required this.version,
    required this.text,
    required this.at,
    required this.sources,
  });

  final int version;
  final String text;
  final DateTime? at;
  final List<MemorySource> sources;
}

/// 只传递核对过的片段，不把整条私聊原文传给界面。
class MemorySource {
  const MemorySource({
    required this.role,
    required this.quote,
    required this.at,
  });

  final String role;
  final String quote;
  final DateTime? at;
}
