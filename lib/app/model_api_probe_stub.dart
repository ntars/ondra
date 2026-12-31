import 'model_api_probe_result.dart';

ModelApiProbeRunner modelApiProbe = probeModelApi;
SavedModelApiKeyReader savedModelApiKey = readSavedModelApiKey;

Future<ModelApiProbeResult> probeModelApi({
  required String baseUrl,
  required String modelId,
  String apiKey = '',
  Duration timeout = const Duration(seconds: 12),
}) async => const ModelApiProbeResult(
  ok: false,
  message: '浏览器预览不能直接测试模型连接，请在桌面端测试。',
);

Future<String?> readSavedModelApiKey({
  required String baseUrl,
  required String modelId,
}) async => null;
