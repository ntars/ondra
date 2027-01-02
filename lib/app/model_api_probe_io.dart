import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'keychain.dart';
import 'model_api_connection_io.dart';
import 'model_api_probe_result.dart';

ModelApiProbeRunner modelApiProbe = probeModelApi;
SavedModelApiKeyReader savedModelApiKey = readSavedModelApiKey;

String _trimSlash(String url) =>
    url.endsWith('/') ? url.substring(0, url.length - 1) : url;

String _shorten(String value, [int max = 140]) {
  final clean = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= max) return clean;
  return '${clean.substring(0, max)}…';
}

String _errorDetail(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final error = decoded['error'];
      if (error is Map && error['message'] is String) {
        return _shorten(error['message'] as String);
      }
      if (decoded['message'] is String) {
        return _shorten(decoded['message'] as String);
      }
    }
  } catch (_) {
    // 不是 JSON：退回截断后的正文。
  }
  return _shorten(body);
}

/// 向用户自己配置的 OpenAI 兼容地址发一次最小补全请求，验证地址、凭据与模型。
///
/// 只向 [baseUrl] 的 `/chat/completions` 发请求；不跟随重定向，避免把
/// Authorization 头带到另一个主机。错误按用户能行动的方向翻译：凭据、
/// 地址/模型、限流、服务暂时不可用、超时/无法连接。
Future<ModelApiProbeResult> probeModelApi({
  required String baseUrl,
  required String modelId,
  String apiKey = '',
  Duration timeout = const Duration(seconds: 12),
}) async {
  final ModelApiConnection connection;
  try {
    connection = ModelApiConnection(baseUrl, modelId);
  } on FormatException catch (error) {
    return ModelApiProbeResult(ok: false, message: error.message);
  }
  if (connection.baseUrl.isEmpty) {
    return const ModelApiProbeResult(ok: false, message: '请填写完整的 HTTP 或 HTTPS API 基础地址。');
  }

  final Uri uri;
  try {
    uri = Uri.parse('${_trimSlash(connection.baseUrl)}/chat/completions');
  } on FormatException {
    return const ModelApiProbeResult(ok: false, message: 'API 基础地址格式不正确。');
  }

  final client = HttpClient()
    ..connectionTimeout = timeout
    ..idleTimeout = const Duration(seconds: 5);
  final started = Stopwatch()..start();
  try {
    final result = await _runProbe(
      client,
      uri,
      modelId: connection.modelId,
      apiKey: apiKey.trim(),
      remaining: () {
        final left = timeout - started.elapsed;
        if (left <= Duration.zero) {
          throw TimeoutException('模型连接测试超时', timeout);
        }
        return left;
      },
    );
    return ModelApiProbeResult(
      ok: result.ok,
      message: result.message,
      httpStatus: result.httpStatus,
      latency: started.elapsed,
    );
  } on TimeoutException {
    final ms = timeout.inMilliseconds;
    final wait = ms >= 1000 ? '${(ms / 1000).toStringAsFixed(ms % 1000 == 0 ? 0 : 1)}s' : '${ms}ms';
    return ModelApiProbeResult(
      ok: false,
      message: '连接超时（$wait）：请检查 API 基础地址、网络与代理设置。',
      latency: started.elapsed,
    );
  } on HandshakeException catch (error) {
    return ModelApiProbeResult(
      ok: false,
      message: 'TLS 握手失败：${_shorten(error.message)}；请检查地址与证书。',
      latency: started.elapsed,
    );
  } on SocketException catch (error) {
    return ModelApiProbeResult(
      ok: false,
      message: '无法连接服务：${_shorten(error.message)}。请检查地址、网络与代理设置。',
      latency: started.elapsed,
    );
  } on Object catch (error) {
    return ModelApiProbeResult(
      ok: false,
      message: '连接测试失败：${_shorten('$error')}',
      latency: started.elapsed,
    );
  } finally {
    client.close(force: true);
  }
}

Future<ModelApiProbeResult> _runProbe(
  HttpClient client,
  Uri uri, {
  required String modelId,
  required String apiKey,
  required Duration Function() remaining,
}) async {
  // 连接阶段交给 HttpClient.connectionTimeout：它会在建连超时时抛
  // SocketException（连接被拒绝时也会立刻抛），不会被外层总超时抢先改写
  // 成「连接超时」。建连之后，响应头与正文共用同一个剩余预算。
  final request = await client.postUrl(uri);
  request.followRedirects = false;
  request.headers.contentType = ContentType.json;
  request.headers.set(HttpHeaders.acceptHeader, 'application/json');
  if (apiKey.isNotEmpty) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
  }
  request.write(
    jsonEncode({
      'model': modelId,
      'messages': [
        {'role': 'user', 'content': 'ping'},
      ],
      'max_tokens': 1,
      'stream': false,
    }),
  );
  final response = await request.close().timeout(remaining());
  final body = await response
      .transform(utf8.decoder)
      .join()
      .timeout(remaining());
  final status = response.statusCode;
  if (status >= 200 && status < 300) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map &&
          decoded['choices'] is List &&
          (decoded['choices'] as List).isNotEmpty) {
        return ModelApiProbeResult(
          ok: true,
          message: '连接成功：模型 $modelId 返回正常。',
          httpStatus: status,
        );
      }
    } catch (_) {
      // 下面统一报告“不是有效回答”。
    }
    final detail = _errorDetail(body);
    return ModelApiProbeResult(
      ok: false,
      message:
          '服务返回了 HTTP $status，但不是有效的 OpenAI Chat Completions 回答'
          '${detail.isEmpty ? '' : '：$detail'}。请检查 API 基础地址与模型 ID。',
      httpStatus: status,
    );
  }
  if (status == 301 || status == 302 || status == 303 || status == 307 || status == 308) {
    return ModelApiProbeResult(
      ok: false,
      message:
          '服务返回了重定向（HTTP $status）。为避免 API Key 被转发到其他地址，连接测试不会跟随重定向；请直接填写最终的 API 基础地址。',
      httpStatus: status,
    );
  }
  if (status == 401 || status == 403) {
    return ModelApiProbeResult(
      ok: false,
      message: '凭据被拒绝（HTTP $status）：请检查 API Key 是否正确、是否有该模型权限。',
      httpStatus: status,
    );
  }
  if (status == 404) {
    final detail = _errorDetail(body);
    return ModelApiProbeResult(
      ok: false,
      message:
          '地址或模型不存在（HTTP 404）：请检查 API 基础地址（通常以 /v1 结尾）和模型 ID'
          '${detail.isEmpty ? '' : '（服务说明：$detail）'}。',
      httpStatus: status,
    );
  }
  if (status == 429) {
    return ModelApiProbeResult(
      ok: false,
      message: '模型服务限流或额度不足（HTTP 429），请稍后重试或检查服务额度。',
      httpStatus: status,
    );
  }
  if (status >= 500) {
    return ModelApiProbeResult(
      ok: false,
      message: '模型服务暂时不可用（HTTP $status），请稍后重试。',
      httpStatus: status,
    );
  }
  final detail = _errorDetail(body);
  return ModelApiProbeResult(
    ok: false,
    message: '连接失败（HTTP $status）${detail.isEmpty ? '' : '：$detail'}',
    httpStatus: status,
  );
}

/// 读取本机凭据文件里该地址之前保存的 API Key；只读、不打印。
Future<String?> readSavedModelApiKey({
  required String baseUrl,
  required String modelId,
}) async {
  try {
    final connection = ModelApiConnection(baseUrl, modelId);
    return await Keychain.read(connection.credentialRef);
  } on Object {
    return null;
  }
}
