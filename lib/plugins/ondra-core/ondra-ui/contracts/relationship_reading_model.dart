
/// 右栏只读当前角色的内核视图。旧库没有新增的三个维度，保留空值。
class RelationshipReading {
  const RelationshipReading({
    required this.stage,
    required this.stageLabel,
    required this.trust,
    this.familiarity,
    this.affection,
    this.intimacy,
    required this.knownDays,
    required this.at,
  });

  /// 阶段 1–5，只升不降。
  final int stage;

  /// 阶段名。内核给的，界面不自己映射一份——两份映射迟早不一致。
  final String stageLabel;

  /// 信任 0…1。
  final double trust;
  final double? familiarity;
  final double? affection;
  final double? intimacy;

  /// 认识多少天。
  final int knownDays;

  /// 最后一次更新时间。
  final DateTime? at;

  /// 信任条画到哪（0…1）。
  double get ratio => trust.clamp(0.0, 1.0);

  /// 旧档只有信任时不替其余维度编造读数。
  Map<String, double> get dimensions => {
    if (familiarity case final v?) '熟悉': v.clamp(0.0, 1.0),
    if (affection case final v?) '好感': v.clamp(0.0, 1.0),
    '信任': ratio,
    if (intimacy case final v?) '亲密': v.clamp(0.0, 1.0),
  };

  static String percent(double ratio) => '${(ratio * 100).round()}%';

  Map<String, String> get percentages =>
      dimensions.map((name, value) => MapEntry(name, percent(value)));
}

/// 读数函数。测试与演示可以换掉它；正式路径就是 `loadDefaultRelationship`。
typedef RelationshipLoader = Future<RelationshipReading?> Function();
