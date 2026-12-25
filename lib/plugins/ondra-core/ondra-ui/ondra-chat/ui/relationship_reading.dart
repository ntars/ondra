library;

import '../../contracts/relationship_reading_model.dart' show RelationshipLoader;
import 'relationship_reading_store.dart' show loadDefaultRelationship;

export '../../contracts/relationship_reading_model.dart';
export 'relationship_reading_store.dart';

/// 右栏用的读数入口。改这个变量等于换数据源（测试、预览、离线）。
RelationshipLoader relationshipLoader = loadDefaultRelationship;
