library;

/// 关系读数的条件导出：桌面读本机 SQLite / Android 原生，Web 如实返回 null。
export 'relationship_reading_stub.dart'
    if (dart.library.io) 'relationship_reading_io.dart';
