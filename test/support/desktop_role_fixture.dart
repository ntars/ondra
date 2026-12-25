import 'dart:convert';
import 'dart:io';

import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/desktop_model_pool_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/stdio_transport_io.dart';

/// Exercise the bundled kernel, with a temporary home and a loopback-only model.
StdioDshTransport roleTransport({
  DesktopModelPool? pool,
  required String runtime,
  required Directory home,
  required String endpoint,
  required String mode,
}) {
  final exe = '$runtime/${Platform.isWindows ? "node.exe" : "node"}';
  final root = '${home.path}/.ondra';
  return StdioDshTransport(
    modelPool: pool,
    desktopProactive: true,
    binary: exe,
    binaryArgs: [
      '--require',
      File('test/support/desktop_proactive_clock.cjs').absolute.path,
      '$runtime/dsh/lib/bin.js',
      '--patch',
      '$runtime/security.patch.yml',
    ],
    environment: {
      for (final k in [
        'SystemRoot',
        'WINDIR',
        'ComSpec',
        'PATH',
        'TEMP',
        'TMP',
        'PATHEXT',
      ])
        if (Platform.environment[k] case final String v) k: v,
      for (final k in ['HOME', 'USERPROFILE', 'APPDATA', 'LOCALAPPDATA'])
        k: home.path,
      'ONDRA_HOME': root,
      'ONDRA_FIXTURE_MODE': mode,
      'ONDRA_FIXTURE_ENDPOINT': endpoint,
      'MAGPIE_API_KEY': 'fixture-only',
    },
    inheritLoginShellEnvironment: false,
    turnTimeout: const Duration(seconds: 30),
  );
}

Future<void> answerRole(
  HttpResponse out,
  String reply, {
  String model = 'group/ntars',
  bool stream = true,
  Map<String, int>? usage,
}) async {
  if (!stream) {
    out.headers.contentType = ContentType.json;
    out.write(
      jsonEncode({
        'id': 'local',
        'object': 'chat.completion',
        'created': 1,
        'model': model,
        'choices': [
          {
            'index': 0,
            'message': {'role': 'assistant', 'content': reply},
            'finish_reason': 'stop',
          },
        ],
      }),
    );
    await out.close();
    return;
  }
  out.headers.contentType = ContentType(
    'text',
    'event-stream',
    charset: 'utf-8',
  );
  for (final choice in [
    {
      'index': 0,
      'delta': {'role': 'assistant', 'content': reply},
      'finish_reason': null,
    },
    {'index': 0, 'delta': <String, dynamic>{}, 'finish_reason': 'stop'},
  ]) {
    out.write(
      'data: ${jsonEncode({
        'id': 'local',
        'object': 'chat.completion.chunk',
        'created': 1,
        'model': model,
        'choices': [choice],
        if (choice['finish_reason'] == 'stop' && usage != null) 'usage': usage,
      })}\n\n',
    );
  }
  out.write('data: [DONE]\n\n');
  await out.close();
}
