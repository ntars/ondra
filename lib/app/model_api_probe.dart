/// 模型 API 连接测试（桌面端真实 HTTP，浏览器预览如实说明做不到）。
library;

export 'model_api_probe_result.dart';
export 'model_api_probe_stub.dart'
    if (dart.library.io) 'model_api_probe_io.dart';
