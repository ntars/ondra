/// 记忆注入时间线的数据源（条件导出）。
///
/// 桌面端读 `~/.ondra/logs/ondra-code.log` 尾部的 `inject.*` 记账；
/// 浏览器没有文件系统，走 stub 如实说明。
library;

export 'memory_injection_source_stub.dart'
    if (dart.library.io) 'memory_injection_source_io.dart';
