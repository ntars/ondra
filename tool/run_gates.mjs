#!/usr/bin/env node
/**
 * 全量门禁运行器：自动发现 `tool/check_*` 并逐个执行。
 *
 * 为什么需要它：门禁脚本靠命名约定自动增长，但 CI 里手写的子集不会跟着长。
 * 新增一道 `check_*` 却没人调用，本地全绿、云端永远不跑，回归就会从门缝里
 * 漏过去。这里按目录发现、不维护第二份名单；遇到不认识的扩展名直接失败，
 * 让「新门禁没被接入」在第一时间暴露，而不是静默跳过。
 *
 * 用法：
 *   node tool/run_gates.mjs          # 跑全部，汇总 通过 / 跳过 / 失败
 *   node tool/run_gates.mjs --list   # 只列出会被执行的脚本（供覆盖门禁核对）
 *
 * 退出码：0 全通过（含显式 SKIP）；1 有失败 / 超时 / 无解释的脚本。
 */
import { readdirSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { dirname, extname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const TOOL_DIR = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(TOOL_DIR, '..');

const DEFAULT_TIMEOUT_MS = 120_000;
const MAX_OUTPUT_BYTES = 32 * 1024 * 1024;

function interpreterFor(file, extension) {
  switch (extension) {
    case '.mjs':
    case '.js':
      return { command: process.execPath, args: [file] };
    case '.py':
      return {
        command: process.env.PYTHON || (process.platform === 'win32' ? 'python' : 'python3'),
        args: [file],
      };
    case '.sh':
      return { command: 'bash', args: [file] };
    case '.dart':
      return {
        command: process.env.DART || (process.platform === 'win32' ? 'dart.bat' : 'dart'),
        args: [file],
      };
    default:
      return null;
  }
}

/** 按文件名排序发现门禁；未知扩展名抛错，不静默跳过。 */
export function discoverGates(toolDir = TOOL_DIR) {
  const dir = resolve(toolDir);
  const entries = readdirSync(dir, { withFileTypes: true })
    .filter((entry) => entry.isFile() && entry.name.startsWith('check_'))
    .map((entry) => entry.name)
    .sort();
  const gates = [];
  const unsupported = [];
  for (const name of entries) {
    const file = join(dir, name);
    const extension = extname(name).toLowerCase();
    const launch = interpreterFor(file, extension);
    if (launch === null) {
      unsupported.push(name);
      continue;
    }
    gates.push({ name, file, command: launch.command, args: launch.args });
  }
  if (unsupported.length > 0) {
    throw new Error(
      `无法识别的门禁脚本扩展名（请在 tool/run_gates.mjs 里补解释器）：${unsupported.join('、')}`,
    );
  }
  return gates;
}

function lastMeaningfulLine(output) {
  const lines = output
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line.length > 0);
  return lines.length === 0 ? '' : lines[lines.length - 1];
}

/** 执行单道门禁，返回 outcome = pass / skip / fail。 */
export function runGate(gate, { cwd = ROOT, timeoutMs = DEFAULT_TIMEOUT_MS, env = process.env } = {}) {
  const started = Date.now();
  const result = spawnSync(gate.command, gate.args, {
    cwd,
    env,
    encoding: 'utf8',
    timeout: timeoutMs,
    maxBuffer: MAX_OUTPUT_BYTES,
  });
  const durationMs = Date.now() - started;
  const output = `${result.stdout ?? ''}${result.stderr ?? ''}`.trimEnd();
  const timedOut = result.error?.code === 'ETIMEDOUT';
  const spawnFailed = result.error != null && !timedOut;
  let outcome;
  if (timedOut || spawnFailed || result.status !== 0) {
    outcome = 'fail';
  } else {
    outcome = lastMeaningfulLine(output).startsWith('SKIP') ? 'skip' : 'pass';
  }
  return {
    name: gate.name,
    file: gate.file,
    outcome,
    exitCode: result.status,
    signal: result.signal,
    timedOut,
    spawnError: spawnFailed ? String(result.error) : null,
    durationMs,
    output,
    summary: lastMeaningfulLine(output),
  };
}

/** 运行目录下全部门禁。 */
export function runGates({
  toolDir = TOOL_DIR,
  cwd = ROOT,
  timeoutMs = DEFAULT_TIMEOUT_MS,
  env = process.env,
} = {}) {
  const gates = discoverGates(toolDir);
  const results = gates.map((gate) => runGate(gate, { cwd, timeoutMs, env }));
  const passed = results.filter((result) => result.outcome === 'pass').length;
  const skipped = results.filter((result) => result.outcome === 'skip').length;
  const failed = results.filter((result) => result.outcome === 'fail');
  return { results, passed, skipped, failed, ok: failed.length === 0 };
}

function main(argv) {
  if (argv.includes('--help') || argv.includes('-h')) {
    process.stdout.write('用法：node tool/run_gates.mjs [--list]\n');
    return 0;
  }
  if (argv.includes('--list')) {
    for (const gate of discoverGates()) process.stdout.write(`${gate.name}\n`);
    return 0;
  }
  const summary = runGates();
  for (const result of summary.results) {
    const seconds = (result.durationMs / 1000).toFixed(1);
    if (result.outcome === 'fail') {
      console.error(`\n[FAIL] ${result.name}（${seconds}s，退出码 ${result.exitCode ?? '无'}）`);
      if (result.timedOut) console.error('  · 超时被终止');
      if (result.spawnError) console.error(`  · 无法启动：${result.spawnError}`);
      if (result.output) console.error(result.output.replace(/^/gm, '  '));
      continue;
    }
    if (result.outcome === 'skip') {
      console.log(`[SKIP] ${result.name}（${seconds}s）${result.summary}`);
      continue;
    }
    const warnings = result.output
      .split(/\r?\n/)
      .map((line) => line.trim())
      .filter((line) => line.startsWith('WARN') || line.startsWith('::warning'));
    for (const warning of warnings) {
      // GitHub Actions 只认「行首」的 ::warning，不能加前缀吞掉体积告警。
      console.log(warning.startsWith('::warning') ? warning : `[WARN] ${warning}`);
    }
    console.log(`[PASS] ${result.name}（${seconds}s）${result.summary}`);
  }
  console.log(
    `\n门禁汇总：${summary.passed} 通过 / ${summary.skipped} 跳过 / ` +
      `${summary.failed.length} 失败（共 ${summary.results.length} 道）`,
  );
  return summary.ok ? 0 : 1;
}

const invokedPath = process.argv[1] ? pathToFileURL(resolve(process.argv[1])).href : '';
if (invokedPath === import.meta.url) {
  try {
    process.exit(main(process.argv.slice(2)));
  } catch (error) {
    console.error(`FAIL 门禁运行器：${error?.message ?? error}`);
    process.exit(1);
  }
}
