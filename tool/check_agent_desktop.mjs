#!/usr/bin/env node
/**
 * 内置桌面代理插件门禁（agent-desktop）。
 *
 * 验证插件本身与打包内容，不触发真实桌面输入：
 * - 包元数据、随包二进制（macOS / Windows / Linux）与许可证在位；
 * - 工具清单覆盖 QQ / 微信 / 浏览器 / 抖音所需的观察、点击、输入、按键、滚动、
 *   启动/聚焦/列表/关闭、等待与截图；
 * - 参数映射正确（只走参数数组，不经 shell；文本走 --stdin）；
 * - 强制关闭应用必须带 confirm，缺 ref/缺等待条件等负向探针必须失败；
 * - 插件接入方式为 `ctx.inject(['tools'])` 注册，不依赖私有 IPC。
 */
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

const ROOT = new URL('..', import.meta.url).pathname.replace(/\/$/, '');
const ONDRA = join(ROOT, 'plugin-profile/node_modules/@ondra');
const PLUGIN = join(ONDRA, 'cordis-plugin-ondra-agent-desktop');
const VENDOR = join(PLUGIN, 'vendor/agent-desktop');

let ok = 0;
const fails = [];
const check = (label, condition, detail) => {
  if (condition) {
    ok += 1;
    return;
  }
  fails.push(detail === undefined ? label : `${label} —— ${detail}`);
};
const eq = (label, actual, expected) => {
  const same = JSON.stringify(actual) === JSON.stringify(expected);
  check(label, same, same ? undefined : `实际 ${JSON.stringify(actual)}，期望 ${JSON.stringify(expected)}`);
};

// ── 包元数据与随包运行时 ──────────────────────────────────────────────
const pkg = JSON.parse(readFileSync(join(PLUGIN, 'package.json'), 'utf8'));
check('包名正确', pkg.name === '@ondra/cordis-plugin-ondra-agent-desktop', pkg.name);
check('插件元数据无默认禁用标记', pkg.ondra?.disabled !== true, JSON.stringify(pkg.ondra));
check('声明 MIT 许可', pkg.license === 'MIT', pkg.license);
for (const binary of [
  'agent-desktop-darwin-arm64',
  'agent-desktop-darwin-x64',
  'agent-desktop-windows-x64.exe',
  'agent-desktop-linux-x64',
  'agent-desktop-linux-arm64',
  'agent-desktop-macos-helper-darwin-arm64',
]) {
  const actual = binary.replace('windows', 'win32');
  check(`随包二进制存在：${actual}`, existsSync(join(VENDOR, 'bin', actual)), '缺少二进制');
}
check('随包 Apache-2.0 许可文件在', existsSync(join(VENDOR, 'LICENSE')));
const clientSrc = readFileSync(join(PLUGIN, 'lib/client.js'), 'utf8');
check('子进程调用使用参数数组而非 shell 拼接', !/shell\s*:\s*true/.test(clientSrc) && /spawn\(command,\s*args/.test(clientSrc));
const toolsSrc = readFileSync(join(PLUGIN, 'lib/tools.js'), 'utf8');
check('文本输入通过 --stdin', /'--stdin'/.test(toolsSrc));
const indexSrc = readFileSync(join(PLUGIN, 'lib/index.js'), 'utf8');
check('通过 ctx.inject([tools]) 注册工具', indexSrc.includes("ctx.inject(['tools']") && indexSrc.includes('tools.register'));

const profile = JSON.parse(readFileSync(join(ROOT, 'plugin-profile/package.json'), 'utf8'));
check('种子快照清单包含该插件', profile['x-ondra-snapshot']?.order?.includes('@ondra/cordis-plugin-ondra-agent-desktop'));
const patch = readFileSync(join(ROOT, 'plugin-profile/cordis.patch.yml'), 'utf8');
const agentEntry = (patch.match(/- id: agent-desktop\n(?:      .*\n)*/) ?? [''])[0];
check('装配层声明并启用该插件', agentEntry.includes("name: '@ondra/cordis-plugin-ondra-agent-desktop'") && !/disabled:\s*true/.test(agentEntry));

// ── 工具契约与参数映射（假客户端，不触碰真实桌面）────────────────────
const {
  AgentDesktopClient, bundledBinaryPath, parseEnvelope,
} = await import(`file://${join(PLUGIN, 'lib/client.js')}`);
const { invokeTool, toolOutput, TOOL_DEFS } = await import(`file://${join(PLUGIN, 'lib/tools.js')}`);

eq('随包二进制在当前平台可解析（macOS arm64）', typeof bundledBinaryPath('darwin', 'arm64'), 'string');
check('Android 无对应二进制（安卓端跳过）', bundledBinaryPath('android', 'arm64') === null);
check('解析随包 agent-desktop 路径存在', (() => {
  const p = bundledBinaryPath();
  return p !== null && existsSync(p);
})());
eq('parseEnvelope 跳过日志行', parseEnvelope('log\n{"ok":true,"command":"status","data":{}}\n')?.ok, true);

const expectedTools = [
  'desktop_status', 'desktop_list_apps', 'desktop_list_windows', 'desktop_launch',
  'desktop_focus_window', 'desktop_snapshot', 'desktop_find', 'desktop_get',
  'desktop_click', 'desktop_type', 'desktop_set_value', 'desktop_press',
  'desktop_scroll', 'desktop_wait', 'desktop_screenshot', 'desktop_close_app',
  'desktop_mouse_click', 'desktop_mouse_move', 'desktop_mouse_wheel',
  'desktop_hover', 'desktop_drag', 'desktop_element_action', 'desktop_window',
  'desktop_list_displays', 'desktop_list_surfaces', 'desktop_clipboard_get',
  'desktop_clipboard_set', 'desktop_clipboard_clear', 'desktop_list_notifications',
  'desktop_dismiss_notification', 'desktop_dismiss_all_notifications',
];
const names = TOOL_DEFS.map(item => item.name);
check('工具名不重复且全部合规', new Set(names).size === names.length && names.every(n => /^[a-z][a-z0-9_]{1,63}$/.test(n)));
for (const name of expectedTools) check(`包含工具 ${name}`, names.includes(name));
for (const item of TOOL_DEFS) {
  check(`${item.name} 声明权限级`, ['read', 'act', 'spend'].includes(item.level));
  check(`${item.name} 有说明`, typeof item.description === 'string' && item.description.length > 10);
}
const render = toolOutput().render({}, { ok: true, summary: 'ok', result: '{}' });
eq('输出渲染为文本块', render, [{ type: 'text', text: 'ok\n{}' }]);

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
const byName = name => TOOL_DEFS.find(item => item.name === name);

{
  const client = fakeClient();
  const result = await invokeTool(byName('desktop_snapshot'), client, { app: 'QQ', window_id: 'w1' });
  check('snapshot 成功返回', result.ok === true);
  eq('snapshot 参数正确', client.calls[0].args, ['--app', 'QQ', '--window-id', 'w1', '-i', '--compact']);
}
{
  const client = fakeClient();
  await invokeTool(byName('desktop_type'), client, { ref: '@s1:e2', text: '晚上好' });
  eq('type 文本走 stdin 不进参数', [client.calls[0].args, client.calls[0].options.stdin], [['@s1:e2', '--stdin'], '晚上好']);
}
{
  const client = fakeClient();
  const clicked = await invokeTool(byName('desktop_click'), client, { ref: '@s1:e2', kind: 'double_click' });
  check('double_click 自动带 --headed', clicked.ok === true && client.calls[0].args.includes('--headed'));
  const scrolled = await invokeTool(byName('desktop_scroll'), client, { ref: '@s1:e1', direction: 'down', amount: 5 });
  check('scroll 参数正确', scrolled.ok === true && client.calls[1].args.join(' ') === '@s1:e1 --direction down --amount 5');
}
{
  const client = fakeClient();
  const refused = await invokeTool(byName('desktop_close_app'), client, { app: 'QQ', force: true });
  check('强制关闭未确认必须拒绝', refused.ok === false && client.calls.length === 0);
  const closed = await invokeTool(byName('desktop_close_app'), client, {
    app: 'QQ', force: true, confirm: 'desktop.close-app',
  });
  check('确认后强制关闭放行', closed.ok === true && client.calls[0].args.join(' ') === 'QQ --force');
}
{
  const client = fakeClient();
  const badWait = await invokeTool(byName('desktop_wait'), client, {});
  const badRef = await invokeTool(byName('desktop_click'), client, { ref: 'e2' });
  check('负向：空等待与无 @ 引用被拒', badWait.ok === false && badRef.ok === false && client.calls.length === 0);
  const launched = await invokeTool(byName('desktop_launch'), client, { app: 'WeChat', activate: true });
  check('launch 支持 activate', launched.ok === true && client.calls[0].command === 'launch' && client.calls[0].args.includes('--activate'));
}
{
  const client = fakeClient();
  const shot = await invokeTool(byName('desktop_screenshot'), client, { app: 'QQ' });
  check('screenshot 保存到临时 PNG', shot.ok === true && /\.png$/.test(client.calls[0].args[0]));
}
check('不声明需要 Android 运行时', !/android/i.test(toolsSrc) || !/ADB/.test(toolsSrc));

if (fails.length > 0) {
  console.error(`FAIL agent-desktop 桌面代理门禁（${fails.length} 项失败 / ${ok} 项通过）`);
  for (const line of fails) console.error(`  · ${line}`);
  process.exit(1);
}
console.log(`OK agent-desktop 桌面代理门禁通过（${ok} 项断言：${TOOL_DEFS.length} 工具参数映射、内置完整桌面运行、默认启用、可开关与负向探针）`);
