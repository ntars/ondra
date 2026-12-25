import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/desktop_model_pool_io.dart';

void main() {
  test('20 个角色共用两路模型，前台优先，取消、撤回和断连都释放名额', () async {
    final pool = await DesktopModelPool.start();
    addTearDown(pool.close);
    pool.foreground = 'role-19';
    final keys = [for (int i = 0; i < 20; i++) pool.register('role-$i')];
    final runtime = Platform.environment['ONDRA_TEST_RUNTIME'];
    final exe = runtime == null
        ? 'node'
        : '$runtime/${Platform.isWindows ? 'node.exe' : 'node'}';
    final result = await Process.run(
      exe,
      ['test/support/desktop_model_pool.mjs'],
      environment: {'FIXTURE_KEYS': jsonEncode(keys)},
    );
    expect(result.exitCode, 0, reason: result.stderr.toString());
    for (final (i, env) in keys.indexed) {
      pool.revoke(env['ONDRA_MODEL_POOL_KEY']!);
      expect(pool.inUse('role-$i'), isFalse);
    }
  });
}
