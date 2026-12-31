import 'memory_injection_model.dart';

Future<MemoryInjectionTimeline> loadMemoryInjectionLog({String? logPath}) async {
  return const MemoryInjectionTimeline(
    turns: [],
    note: '浏览器预览没有本地文件系统，读不到插件日志；请在桌面端查看召回时间线。',
  );
}
