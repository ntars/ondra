#!/usr/bin/env node
/**
 * 可复现性能基准：Dart 侧冷启动路径 + 关键界面切换帧耗时。
 *
 * 用法：
 *   node tool/benchmark.mjs [--iterations 5] [--out benchmarks/latest.json] [--table]
 *
 * 默认把机器可读的 JSON 打到 stdout；--out 同时写文件；--table 改为固定格式表格。
 *
 * 测量范围（详见 test/ondra_benchmark.dart）：
 *   - flutter test / flutter_tester 无头环境下，真实 OndraApp 的 BootScreen 首帧、
 *     启动屏切主壳首帧、settingsClient 首次读偏好耗时；
 *   - 主壳稳定后切换 10 个注册模块的首帧构建/布局耗时（3 轮共 30 个样本）。
 * 不测量：桌面进程启动、Flutter engine/GPU 光栅化、真实 vsync 屏幕帧率、700ms
 * 启动屏墙钟停留、首帧后内核/插件/备份等后台步骤。真机帧率仍需真机验证。
 *
 * 退出码：0 成功或明确 SKIP（例如没装 flutter）；1 基准自身运行失败。
 */
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { cpus, homedir, release, tmpdir, totalmem } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const TOOL_DIR = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(TOOL_DIR, '..');

function argValue(name) {
  const index = process.argv.indexOf(name);
  if (index < 0) return null;
  const value = process.argv[index + 1];
  return value && !value.startsWith('--') ? value : null;
}

const tableMode = process.argv.includes('--table');
const iterationsArg = argValue('--iterations');
const outArg = argValue('--out');
const iterations = iterationsArg ? Number(iterationsArg) : 5;
if (!Number.isInteger(iterations) || iterations <= 0) {
  console.error('FAIL --iterations 必须是正整数');
  process.exit(1);
}

const flutter = process.env.FLUTTER ?? 'flutter';
const flutterCheck = spawnSync(flutter, ['--version', '--machine'], {
  cwd: ROOT,
  encoding: 'utf8',
  timeout: 60_000,
});
if (flutterCheck.error || flutterCheck.status !== 0) {
  console.log(
    `SKIP 未找到可用的 flutter（${flutterCheck.error?.message ?? `exit ${flutterCheck.status}`}）；` +
      '基准不猜测环境数字，请安装 Flutter stable 后重试。',
  );
  process.exit(0);
}

let flutterVersion = 'unknown';
try {
  const info = JSON.parse(flutterCheck.stdout);
  flutterVersion = `${info.frameworkVersion ?? info.flutterVersion ?? 'unknown'} (${
    info.channel ?? 'unknown'
  }) · Dart ${info.dartSdkVersion ?? 'unknown'}`;
} catch {
  const line = (flutterCheck.stdout || '').split('\n').find((l) => l.trim());
  if (line) flutterVersion = line.trim();
}

function runCapture(command, args, options = {}) {
  return spawnSync(command, args, {
    cwd: ROOT,
    encoding: 'utf8',
    timeout: options.timeout ?? 30_000,
  });
}

function gitValue(args) {
  const r = runCapture('git', args, { timeout: 10_000 });
  return r.status === 0 ? r.stdout.trim() : '';
}

// 隔离 HOME / 偏好 / profile，避免读写真实 ~/.ondra；并保留原本的 PUB_CACHE。
const isolatedHome = mkdtempSync(join(tmpdir(), 'ondra-bench-home-'));
const resultFile = join(isolatedHome, 'benchmark-result.json');
const originalHome = process.env.HOME || homedir();
const env = {
  ...process.env,
  HOME: isolatedHome,
  USERPROFILE: isolatedHome,
  ONDRA_HOME: join(isolatedHome, '.ondra'),
  ONDRA_DSH_HOME: join(isolatedHome, '.ondra', 'dsh'),
  DSH_HOME: join(isolatedHome, '.ondra', 'dsh'),
  ONDRA_BENCH_OUT: resultFile,
  ONDRA_BENCH_ITERATIONS: String(iterations),
  PUB_CACHE: process.env.PUB_CACHE || join(originalHome, '.pub-cache'),
  FLUTTER_SUPPRESS_ANALYTICS: 'true',
};

let result;
let testRun;
try {
  testRun = spawnSync(
    flutter,
    ['test', 'test/ondra_benchmark.dart', '--reporter', 'compact'],
    { cwd: ROOT, env, encoding: 'utf8', timeout: 180_000 },
  );
  if (testRun.error) {
    console.log(
      `SKIP 基准无法在无桌面环境运行：${testRun.error.message}（可改用 node tool/run_gates.mjs 跑常规门禁）`,
    );
    process.exit(0);
  }
  if (testRun.status !== 0) {
    // 失败时保留可定位的尾部日志，但不把计时抖动算成“性能不达标”。
    const tail = `${testRun.stdout ?? ''}${testRun.stderr ?? ''}`
      .trim()
      .split('\n')
      .slice(-12)
      .join('\n');
    console.error(`FAIL benchmark 测试未完成（exit ${testRun.status}）：\n${tail}`);
    process.exit(1);
  }
  if (!existsSync(resultFile)) {
    console.error('FAIL benchmark 测试结束但没有写出结果 JSON');
    process.exit(1);
  }
  result = JSON.parse(readFileSync(resultFile, 'utf8'));
} finally {
  rmSync(isolatedHome, { recursive: true, force: true });
}

const summary = {
  schema: 1,
  command: `node tool/benchmark.mjs --iterations ${iterations}`,
  environment: {
    measured_at_utc: result.measured_at,
    os: `${process.platform} ${process.arch}`,
    os_release: release(),
    cpu: cpus()[0]?.model ?? 'unknown',
    memory_gib: Math.round((totalmem() / (1024 ** 3)) * 10) / 10,
    node: process.version,
    flutter: flutterVersion,
    dart: result.dart_version,
    git_commit: gitValue(['rev-parse', '--short', 'HEAD']),
    git_branch: gitValue(['branch', '--show-current']),
  },
  metrics: result.metrics,
  boundary: result.boundary,
};

if (outArg) {
  const target = resolve(ROOT, outArg);
  mkdirSync(dirname(target), { recursive: true });
  writeFileSync(target, `${JSON.stringify(summary, null, 2)}\n`, 'utf8');
}

if (tableMode) {
  const startup = summary.metrics.startup;
  const frame = summary.metrics.frame;
  const row = (name, stats) =>
    `${name}\t${stats.count}\t${stats.min_ms}\t${stats.median_ms}\t${stats.p95_ms}\t${stats.max_ms}`;
  console.log(`environment\t${summary.environment.os}\t${summary.environment.cpu}`);
  console.log(`measured_at_utc\t${summary.environment.measured_at_utc}`);
  console.log(`flutter\t${summary.environment.flutter}`);
  console.log(`metric\tcount\tmin_ms\tmedian_ms\tp95_ms\tmax_ms`);
  console.log(row('prefs_load_cold_ms', {
    count: 1,
    min_ms: startup.prefs_load_cold_ms,
    median_ms: startup.prefs_load_cold_ms,
    p95_ms: startup.prefs_load_cold_ms,
    max_ms: startup.prefs_load_cold_ms,
  }));
  console.log(row('boot_screen_first_frame_ms', startup.boot_screen_first_frame_ms));
  console.log(row('main_shell_first_frame_ms', startup.main_shell_first_frame_ms));
  console.log(row('page_switch_frame_ms', frame.page_switch_frame_ms));
  console.log(`configured_boot_hold_ms\t${startup.configured_boot_hold_ms}`);
  console.log(`derived_fps_from_median_frame_ms\t${frame.derived_fps_from_median_frame_ms}`);
} else {
  console.log(JSON.stringify(summary, null, 2));
}
