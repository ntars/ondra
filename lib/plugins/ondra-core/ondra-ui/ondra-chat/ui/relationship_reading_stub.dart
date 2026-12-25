import '../../contracts/relationship_reading_model.dart' show RelationshipReading;

/// Web 兜底：浏览器里没有本机 sqlite3，读不到关系库。
Future<RelationshipReading?> loadRelationship({
  String? dbPath,
  String? personaId,
  bool allowLegacy = true,
}) async => null;

/// Web 兜底：没有本机角色库可读。
Future<RelationshipReading?> loadDefaultRelationship() async => null;
