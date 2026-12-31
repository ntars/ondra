import 'package:material_ui/material_ui.dart' hide Text;

import 'memory_types.dart';

/// 记忆点的类别。四档**黑度**，不是四种颜色：单色界面里靠明度分层次，
/// 再淡就要和连线抢注意力，再深四档就分不开了。
enum MemoryKind { fact, preference, event, self }

extension MemoryKindSpec on MemoryKind {
  String get label => switch (this) {
    MemoryKind.fact => '事实',
    MemoryKind.preference => '偏好',
    MemoryKind.event => '事件',
    MemoryKind.self => '自我',
  };

  Color get color => switch (this) {
    MemoryKind.fact => const Color(0xFF1C1F28),
    MemoryKind.preference => const Color(0xFF6E7379),
    MemoryKind.event => const Color(0xFFA6ABB1),
    MemoryKind.self => const Color(0xFF3D4249),
  };
}

/// 一个记忆点：坐标是归一化的（0–1），画布怎么变都按比例铺。
///
/// [strength] 是这条记忆的强度，决定节点大小、连线深浅与连线上脉冲的亮度。
/// [links] 存的是「和哪几个记忆点连着」，是同一份列表里的下标。
///
/// 形状来自 `ondra-memory` 插件（`MemoryPoint { id, text, kind, createdAt,
/// lastUsedAt, hits, links }`）；这里只保留画图需要的那些字段，
/// 免得界面替插件改数据结构。
class MemoryPoint {
  const MemoryPoint({
    required this.record,
    required this.label,
    required this.kind,
    required this.x,
    required this.y,
    required this.strength,
    this.links = const [],
    this.recalledAt = '—',
  });

  final MemoryRecord record;
  final String label;
  final MemoryKind kind;
  final double x;
  final double y;
  final double strength;
  final List<int> links;
  final String recalledAt;
}
/// `category` → 四档黑度。库里的值是内核定的，不认识的归到「事实」。
MemoryKind memoryKindOf(String category) => switch (category) {
  'preference' => MemoryKind.preference,
  'event' => MemoryKind.event,
  'self' => MemoryKind.self,
  _ => MemoryKind.fact,
};

/// 把 `memory_link.relation` 翻成界面能读懂的词。未知关系原样展示，
/// 不为它编造语义；空关系显示「关联」。
String memoryRelationLabel(String relation) {
  final value = relation.trim();
  return switch (value) {
    'same_topic' => '同主题',
    'continuation' => '事件进展',
    'cooccur' => '共现',
    'surreal' => '荒诞联想',
    'approved' => '人工批准',
    '' => '关联',
    _ => value,
  };
}

/// 从当前事实出发的一跳关联（只读投影）。
class MemoryChainLink {
  const MemoryChainLink({required this.link, required this.other});

  final MemoryLinkRecord link;
  final MemoryRecord other;
}

/// 找出 [factId] 的可见一跳关联，按权重从高到低排列；端点不在本次快照里的
/// 边、自环都不返回。边表是无向的，两个方向都算。
List<MemoryChainLink> memoryChainLinks(
  MemorySnapshot snapshot,
  String factId,
) {
  final byId = <String, MemoryRecord>{
    for (final fact in snapshot.facts) fact.id: fact,
  };
  final out = <MemoryChainLink>[];
  for (final link in snapshot.links) {
    final otherId = link.from == factId
        ? link.to
        : (link.to == factId ? link.from : null);
    if (otherId == null || otherId == factId) continue;
    final other = byId[otherId];
    if (other == null) continue;
    out.add(MemoryChainLink(link: link, other: other));
  }
  out.sort((a, b) {
    final weight = b.link.weight.compareTo(a.link.weight);
    if (weight != 0) return weight;
    final relation = memoryRelationLabel(
      a.link.relation,
    ).compareTo(memoryRelationLabel(b.link.relation));
    if (relation != 0) return relation;
    return a.other.id.compareTo(b.other.id);
  });
  return out;
}
