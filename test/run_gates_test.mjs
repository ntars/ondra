/**
 * 全量门禁运行器的回归测试。
 *
 * 运行器是 CI 的唯一入口：发现漏一个、失败判成通过、或遇到新扩展名静默跳过，
 * 都会让「门禁全绿」变成假绿。这里不跑真实门禁（太慢），只用临时目录里的
 * 小脚本验证发现、分类与退出语义。
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { discoverGates, runGates } from '../tool/run_gates.mjs';

const TOOL_DIR = fileURLToPath(new URL('../tool', import.meta.url));

function tempToolDir(scripts) {
  const dir = mkdtempSync(join(tmpdir(), 'ondra-run-gates-'));
  for (const [name, body] of Object.entries(scripts)) {
    writeFileSync(join(dir, name), body, 'utf8');
  }
  return dir;
}

test('发现仓库全部 tool/check_*，不依赖手写名单', () => {
  const gates = discoverGates(TOOL_DIR);
  const onDisk = readdirSync(TOOL_DIR, { withFileTypes: true })
    .filter((entry) => entry.isFile() && entry.name.startsWith('check_'))
    .map((entry) => entry.name)
    .sort();
  assert.deepEqual(gates.map((gate) => gate.name), onDisk);
  assert.ok(gates.some((gate) => gate.name === 'check_version_anchor.mjs'));
  assert.ok(gates.some((gate) => gate.name === 'check_gates_coverage.mjs'));
});

test('未知扩展名直接报错，不能静默跳过新门禁', () => {
  const dir = tempToolDir({ 'check_future.ts': "console.log('OK');\n" });
  try {
    assert.throws(() => discoverGates(dir), /check_future\.ts/);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('区分通过 / 显式跳过 / 失败，并保留失败输出', () => {
  const dir = tempToolDir({
    'check_ok.mjs': "console.log('OK fixture');\n",
    'check_skip.mjs': "console.log('SKIP 缺运行时');\n",
    'check_fail.mjs': "console.error('FAIL fixture detail');\nprocess.exit(1);\n",
  });
  try {
    const summary = runGates({ toolDir: dir, cwd: dir, timeoutMs: 30_000 });
    const byName = Object.fromEntries(summary.results.map((result) => [result.name, result]));
    assert.equal(summary.results.length, 3);
    assert.equal(byName['check_ok.mjs'].outcome, 'pass');
    assert.equal(byName['check_skip.mjs'].outcome, 'skip');
    assert.equal(byName['check_fail.mjs'].outcome, 'fail');
    assert.equal(summary.passed, 1);
    assert.equal(summary.skipped, 1);
    assert.equal(summary.failed.length, 1);
    assert.equal(summary.ok, false);
    assert.match(byName['check_fail.mjs'].output, /FAIL fixture detail/);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('SKIP 后面又给出 OK 的门禁按通过算（部分跳过不等于整道跳过）', () => {
  const dir = tempToolDir({
    'check_partial.mjs': "console.log('SKIP 依赖 L2 未实现');\nconsole.log('OK 其余 12 项通过');\n",
  });
  try {
    const summary = runGates({ toolDir: dir, cwd: dir, timeoutMs: 30_000 });
    assert.equal(summary.results[0].outcome, 'pass');
    assert.equal(summary.ok, true);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('超时会判失败而不是空等', () => {
  const dir = tempToolDir({
    'check_hang.mjs': "setTimeout(() => console.log('OK too late'), 10_000);\n",
  });
  try {
    const summary = runGates({ toolDir: dir, cwd: dir, timeoutMs: 300 });
    assert.equal(summary.results[0].outcome, 'fail');
    assert.equal(summary.results[0].timedOut, true);
    assert.equal(summary.ok, false);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
