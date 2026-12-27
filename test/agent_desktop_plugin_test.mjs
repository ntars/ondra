import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import test from 'node:test';

import {
  AgentDesktopClient,
  bundledBinaryPath,
  parseEnvelope,
  resolveBinary,
} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-agent-desktop/lib/client.js';
import {
  invokeTool,
  toolOutput,
  TOOL_DEFS,
} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-agent-desktop/lib/tools.js';

const tool = name => {
  const found = TOOL_DEFS.find(item => item.name === name);
  assert.ok(found, `缺少工具 ${name}`);
  return found;
};

function fakeClient() {
  const calls = [];
  return {
    calls,
    available: true,
    async run(command, args, options = {}) {
      calls.push({ command, args, options });
      return { envelope: { ok: true, command, data: { app: 'QQ', ref_count: 2, snapshot_id: 's1' } } };
    },
  };
}

test('工具清单覆盖观察、操作与应用管理且命名合规', () => {
  const names = TOOL_DEFS.map(item => item.name);
  assert.equal(new Set(names).size, names.length);
  for (const item of TOOL_DEFS) {
    assert.match(item.name, /^[a-z][a-z0-9_]{1,63}$/);
    assert.ok(item.description.length > 10);
    assert.equal(item.parameters.type, 'object');
    assert.equal(item.parameters.additionalProperties, false);
  }
  for (const required of [
    'desktop_status', 'desktop_list_apps', 'desktop_list_windows', 'desktop_launch',
    'desktop_focus_window', 'desktop_snapshot', 'desktop_find', 'desktop_click',
    'desktop_type', 'desktop_press', 'desktop_scroll', 'desktop_wait',
    'desktop_screenshot', 'desktop_close_app',
  ]) assert.ok(names.includes(required), `缺少 ${required}`);
  const output = toolOutput();
  assert.deepEqual(output.render({}, { ok: true, summary: 'ok', result: '{}' }), [{ type: 'text', text: 'ok\n{}' }]);
});

test('快照、点击、输入与滚动映射到 agent-desktop 参数', async () => {
  const client = fakeClient();
  const snapshot = await invokeTool(tool('desktop_snapshot'), client, {
    app: 'QQ', window_id: 'w1', compact: true, interactive_only: true,
  });
  assert.equal(snapshot.ok, true);
  assert.deepEqual(client.calls[0], {
    command: 'snapshot',
    args: ['--app', 'QQ', '--window-id', 'w1', '-i', '--compact'],
    options: { stdin: undefined },
  });

  const typed = await invokeTool(tool('desktop_type'), client, { ref: '@s1:e2', text: '晚上好' });
  assert.equal(typed.ok, true);
  assert.equal(client.calls[1].command, 'type');
  assert.deepEqual(client.calls[1].args, ['@s1:e2', '--stdin']);
  assert.equal(client.calls[1].options.stdin, '晚上好');

  const clicked = await invokeTool(tool('desktop_click'), client, { ref: '@s1:e2', kind: 'double_click' });
  assert.equal(clicked.ok, true);
  assert.equal(client.calls[2].command, 'double-click');
  assert.ok(client.calls[2].args.includes('--headed'));

  const scrolled = await invokeTool(tool('desktop_scroll'), client, { ref: '@s1:e1', direction: 'up', amount: 5 });
  assert.equal(scrolled.ok, true);
  assert.deepEqual(client.calls[3].args, ['@s1:e1', '--direction', 'up', '--amount', '5']);
});

test('强制关闭应用必须显式确认，没有操作时不发送预测命令', async () => {
  const client = fakeClient();
  const refused = await invokeTool(tool('desktop_close_app'), client, { app: 'QQ', force: true });
  assert.equal(refused.ok, false);
  assert.match(refused.summary, /desktop\.close-app/);
  assert.equal(client.calls.length, 0);

  const closed = await invokeTool(tool('desktop_close_app'), client, {
    app: 'QQ', force: true, confirm: 'desktop.close-app',
  });
  assert.equal(closed.ok, true);
  assert.deepEqual(client.calls[0].args, ['QQ', '--force']);
});

test('等待与截图参数有效；非法参数返回失败而非抛错', async () => {
  const client = fakeClient();
  const invalidWait = await invokeTool(tool('desktop_wait'), client, {});
  assert.equal(invalidWait.ok, false);
  assert.equal(client.calls.length, 0);

  const waited = await invokeTool(tool('desktop_wait'), client, { text: '登录', app: 'WeChat', timeout_ms: 5000 });
  assert.equal(waited.ok, true);
  assert.deepEqual(client.calls[0].args, ['--app', 'WeChat', '--text', '登录', '--timeout', '5000']);

  const shot = await invokeTool(tool('desktop_screenshot'), client, { app: 'QQ' });
  assert.equal(shot.ok, true);
  assert.match(shot.summary, /截图已保存/);
  assert.match(client.calls[1].args[0], /ondra-desktop-shot-.*\.png$/);
});


test('鼠标坐标、窗口动作与剪贴板工具映射正确', async () => {
  const client = fakeClient();
  const mouse = await invokeTool(tool('desktop_mouse_click'), client, { x: -10, y: 20, headed: true });
  assert.equal(mouse.ok, true);
  assert.deepEqual(client.calls[0].args, ['--xy=-10,20', '--headed']);

  const windowAction = await invokeTool(tool('desktop_window'), client, { action: 'resize', app: 'QQ', width: 800, height: 600 });
  assert.equal(windowAction.ok, true);
  assert.deepEqual(client.calls[1].args, ['--app', 'QQ', '--width', '800', '--height', '600']);

  const clipboard = await invokeTool(tool('desktop_clipboard_set'), client, { text: '复制我' });
  assert.equal(clipboard.ok, true);
  assert.equal(client.calls[2].command, 'clipboard-set');
  assert.deepEqual(client.calls[2].args, ['--stdin']);
  assert.equal(client.calls[2].options.stdin, '复制我');

  const selectMissing = await invokeTool(tool('desktop_element_action'), client, { action: 'select', ref: '@s1:e1' });
  assert.equal(selectMissing.ok, false);
});

test('JSON envelope 解析能跳过日志行；随包二进制存在', () => {
  const parsed = parseEnvelope('log line\n{"version":"2.7","ok":true,"command":"status","data":{}}\n');
  assert.equal(parsed.ok, true);
  assert.equal(parseEnvelope('not json'), null);

  const binary = bundledBinaryPath();
  if (binary !== null) assert.equal(existsSync(binary), true, `缺少随包二进制 ${binary}`);
  const resolved = resolveBinary(undefined);
  assert.ok(resolved === null || typeof resolved === 'string');
  assert.equal(new AgentDesktopClient({ binary: '/definitely/missing', platform: 'android', arch: 'arm64' }).available, false);
});
