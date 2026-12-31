/// 一次自定义模型 API / 本机网关连接测试的结论。
///
/// 测试只访问用户在设置里填写的那个地址（或默认本机 Magpie 地址），不经过
/// 后端、不上传其他位置；密钥只放在本次请求的 Authorization 头里。
library;

const String ondraLocalGatewayBaseUrl = 'http://127.0.0.1:3425/v1';
const String ondraLocalGatewayModel = 'group/ntars';

class ModelApiProbeResult {
  const ModelApiProbeResult({
    required this.ok,
    required this.message,
    this.httpStatus,
    this.latency,
  });

  final bool ok;
  final String message;

  /// HTTP 状态码；网络错误/参数校验失败时为 null。
  final int? httpStatus;

  /// 从发出请求到读完响应的墙钟耗时；参数校验失败或未发请求时为 null。
  final Duration? latency;
}

/// 可注入的连接测试入口（widget 测试用 fake，避免真实网络）。
typedef ModelApiProbeRunner =
    Future<ModelApiProbeResult> Function({
      required String baseUrl,
      required String modelId,
      String apiKey,
      Duration timeout,
    });

/// 读取之前保存过的 API Key（地址与模型相同、输入框留空时沿用）。
typedef SavedModelApiKeyReader =
    Future<String?> Function({required String baseUrl, required String modelId});
