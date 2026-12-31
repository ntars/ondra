import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/app/keychain.dart';
import 'package:ondra/app/model_api_connection_io.dart';
import 'package:ondra/app/model_api_probe_io.dart';

/// 连接测试只打用户自己填写的地址：这里全部用本机 loopback HttpServer 验证，
/// 不发任何外部网络请求。
void main() {
  test('自定义 API 连接测试：发一次最小补全请求并校验地址、鉴权与模型', () async {
    final requests = <({String method, String path, String auth, String body})>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      requests.add((
        method: request.method,
        path: request.uri.path,
        auth: request.headers.value(HttpHeaders.authorizationHeader) ?? '',
        body: body,
      ));
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'choices': [
          {'message': {'role': 'assistant', 'content': 'ok'}},
        ],
      }));
      await request.response.close();
    });

    final result = await probeModelApi(
      baseUrl: 'http://127.0.0.1:${server.port}/v1/',
      modelId: 'demo-model',
      apiKey: ' sk-test ',
    );

    expect(result.ok, isTrue, reason: result.message);
    expect(result.message, contains('连接成功'));
    expect(result.httpStatus, 200);
    expect(result.latency, isNotNull);
    expect(requests, hasLength(1));
    final request = requests.single;
    expect(request.method, 'POST');
    expect(request.path, '/v1/chat/completions');
    expect(request.auth, 'Bearer sk-test');
    final sent = jsonDecode(request.body) as Map<String, dynamic>;
    expect(sent['model'], 'demo-model');
    expect(sent['max_tokens'], 1);
    expect(sent['stream'], isFalse);
    expect((sent['messages'] as List).first['content'], 'ping');
  });

  test('401/403/404/429/5xx 翻译成用户可行动的错误说明', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final status = int.parse(request.uri.pathSegments.first);
      request.response.statusCode = status;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'error': {'message': 'provider says $status'},
      }));
      await request.response.close();
    });

    Future<String> messageFor(int status) async {
      final result = await probeModelApi(
        baseUrl: 'http://127.0.0.1:${server.port}/$status',
        modelId: 'demo-model',
        apiKey: 'sk-test',
      );
      expect(result.ok, isFalse, reason: 'HTTP $status 不应判定为连接成功');
      expect(result.httpStatus, status);
      return result.message;
    }

    expect(await messageFor(401), contains('凭据被拒绝'));
    expect(await messageFor(401), contains('API Key'));
    expect(await messageFor(403), contains('凭据被拒绝'));
    expect(await messageFor(404), contains('地址或模型不存在'));
    expect(await messageFor(404), contains('provider says 404'));
    expect(await messageFor(429), contains('限流或额度不足'));
    expect(await messageFor(500), contains('暂时不可用'));
    expect(await messageFor(400), contains('连接失败（HTTP 400）'));
    expect(await messageFor(400), contains('provider says 400'));
  });

  test('2xx 无效响应判失败；重定向不跟随，避免 API Key 被带到别处', () async {
    var leakedHits = 0;
    final target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => target.close(force: true));
    target.listen((request) async {
      leakedHits += 1;
      request.response.statusCode = 200;
      request.response.write('{}');
      await request.response.close();
    });
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path.startsWith('/redirect')) {
        request.response.statusCode = HttpStatus.found;
        request.response.headers.set(
          HttpHeaders.locationHeader,
          'http://127.0.0.1:${target.port}/leak',
        );
        await request.response.close();
        return;
      }
      request.response.statusCode = 200;
      request.response.write('not-json');
      await request.response.close();
    });

    final badBody = await probeModelApi(
      baseUrl: 'http://127.0.0.1:${server.port}/bad',
      modelId: 'demo-model',
      apiKey: 'sk-test',
    );
    expect(badBody.ok, isFalse);
    expect(badBody.message, contains('不是有效的 OpenAI Chat Completions 回答'));

    final redirect = await probeModelApi(
      baseUrl: 'http://127.0.0.1:${server.port}/redirect',
      modelId: 'demo-model',
      apiKey: 'sk-test',
    );
    expect(redirect.ok, isFalse);
    expect(redirect.httpStatus, 302);
    expect(redirect.message, contains('重定向'));
    expect(redirect.message, contains('不会跟随重定向'));
    expect(leakedHits, 0);
  });

  test('地址不合法时不发请求；超时与无法连接给明确原因', () async {
    var hits = 0;
    final slow = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => slow.close(force: true));
    slow.listen((request) async {
      hits += 1;
      await Future<void>.delayed(const Duration(milliseconds: 600));
      request.response.statusCode = 200;
      request.response.write('{}');
      await request.response.close();
    });

    final invalid = await probeModelApi(
      baseUrl: 'ftp://127.0.0.1/${slow.port}/v1',
      modelId: 'demo-model',
    );
    expect(invalid.ok, isFalse);
    expect(invalid.message, contains('HTTP 或 HTTPS'));
    expect(hits, 0);

    final emptyModel = await probeModelApi(
      baseUrl: 'http://127.0.0.1:${slow.port}/v1',
      modelId: ' ',
    );
    expect(emptyModel.ok, isFalse);
    expect(emptyModel.message, contains('模型 ID'));
    expect(hits, 0);

    final timeout = await probeModelApi(
      baseUrl: 'http://127.0.0.1:${slow.port}/v1',
      modelId: 'demo-model',
      timeout: const Duration(milliseconds: 150),
    );
    expect(timeout.ok, isFalse);
    expect(timeout.message, contains('连接超时'));
    expect(timeout.latency, isNotNull);

    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final deadPort = probe.port;
    await probe.close();
    final refused = await probeModelApi(
      baseUrl: 'http://127.0.0.1:$deadPort/v1',
      modelId: 'demo-model',
      timeout: const Duration(milliseconds: 500),
    );
    expect(refused.ok, isFalse);
    expect(refused.message, contains('无法连接服务'));
  });

  test('地址不变且输入框留空时可读回已保存的 API Key', () async {
    final home = Directory.systemTemp.createTempSync('ondra-probe-key-');
    Keychain.debugDshHomeOverride = home.path;
    addTearDown(() {
      Keychain.debugDshHomeOverride = null;
      home.deleteSync(recursive: true);
    });
    final source = ModelApiConnection('https://saved.example/v1/', 'saved-model');
    await source.save('saved-only-key', dshHome: home.path);
    expect(
      await readSavedModelApiKey(
        baseUrl: 'https://saved.example/v1',
        modelId: 'saved-model',
      ),
      'saved-only-key',
    );
    expect(
      await readSavedModelApiKey(
        baseUrl: 'https://other.example/v1',
        modelId: 'other-model',
      ),
      isNull,
    );
  });
}

