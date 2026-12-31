/// 事件成员与阶段链的只读投影（来自 `memory_event_member` 的只读视图）。
///
/// `memory_event_member` 的主键是 `fact_id`：一条事实至多属于一个主事件。
/// `stage` 是提炼时登记的阶段（open/step/milestone/result/reopen/past），
/// `at` + `ordinal` 决定同事件成员的展示顺序。可选 `annotations` 只在
/// `ondra-memory-graph` 的 `event-annotations` 实验开关开启时读取。
library;

class MemoryEventAnnotation {
  const MemoryEventAnnotation({
    required this.kind,
    required this.hasFocus,
    required this.hasPeer,
    required this.change,
    required this.during,
  });

  /// `report` / `feeling` / `guess` 或未知原值。
  final String kind;
  final bool hasFocus;
  final bool hasPeer;
  final bool change;

  /// `during` 标注数量；只计数，不展开正文。
  final int during;

  bool get isEmpty =>
      kind.isEmpty && !hasFocus && !hasPeer && !change && during == 0;
}

class MemoryEventMember {
  const MemoryEventMember({
    required this.factId,
    required this.eventId,
    required this.stage,
    required this.at,
    required this.ordinal,
    this.annotation,
  });

  final String factId;
  final String eventId;
  final String stage;
  final DateTime? at;
  final int ordinal;
  final MemoryEventAnnotation? annotation;
}

/// 当前角色可见快照内的事件成员投影。
class MemoryEventSnapshot {
  const MemoryEventSnapshot({
    required this.byFact,
    required this.byEvent,
    required this.hiddenByEvent,
    this.note,
    this.annotationsEnabled = false,
    this.annotationsReadable = false,
    this.annotationsNote,
  });

  const MemoryEventSnapshot.empty({
    this.note,
    this.annotationsEnabled = false,
    this.annotationsNote,
  }) : byFact = const {},
       byEvent = const {},
       hiddenByEvent = const {},
       annotationsReadable = false;

  /// 可见事实 id → 其主事件成员。
  final Map<String, MemoryEventMember> byFact;

  /// 事件 id → 同事件可见成员（按 at / ordinal / factId 排序）。
  final Map<String, List<MemoryEventMember>> byEvent;

  /// 事件 id → 同事件、同角色、同会话但不在当前可见快照里的成员数。
  /// 只计数，不返回这些成员的 id 或正文。
  final Map<String, int> hiddenByEvent;

  /// 非空表示这次为什么读不到事件成员（旧库缺视图/缺表/缺列等）。
  final String? note;

  final bool annotationsEnabled;

  /// 是否成功读取了可选事件标注视图。
  final bool annotationsReadable;

  /// 可选事件标注的降级/开关说明（开关关闭、缺列、坏行等）。
  final String? annotationsNote;

  bool get isEmpty => byFact.isEmpty;
}

String memoryEventStageLabel(String stage) => switch (stage.trim()) {
  'open' => '开端',
  'step' => '进展',
  'milestone' => '转折',
  'result' => '结果',
  'reopen' => '重新开始',
  'past' => '此前结果（以后续为准）',
  '' => '未记录阶段',
  final other => other,
};

String memoryEventAnnotationSummary(MemoryEventAnnotation annotation) {
  final parts = <String>[];
  if (annotation.kind.isNotEmpty) {
    parts.add(switch (annotation.kind) {
      'report' => '报告',
      'feeling' => '感受',
      'guess' => '猜测',
      final other => other,
    });
  }
  if (annotation.hasFocus) parts.add('聚焦');
  if (annotation.hasPeer) parts.add('涉及人物');
  if (annotation.change) parts.add('有变化');
  if (annotation.during > 0) parts.add('期间发生 ${annotation.during} 件');
  return parts.join(' · ');
}
