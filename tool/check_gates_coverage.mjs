#!/usr/bin/env node
/**
 * 门禁覆盖门禁：CI 必须真的执行全量门禁、静态分析、插件类型自检与自检单测。
 *
 * 背景：README 与发布文档宣称「151 道门禁全绿」，但 GitHub Actions 的
 * gates.yml 只在各步里手写了 71 道 `tool/check_*`，另外 81 道从未在云端
 * 运行；`flutter analyze` 也不在 CI 里，于是「自检三件套」实际只跑了
 * `flutter test` 和插件类型自检。手写名单还会随新增门禁继续腐烂。
 *
 * 本门禁钉三件事：
 * 1. `.github/workflows/gates.yml` 调用自动发现的全量运行器，并保留
 *    `flutter analyze`、`tool/typecheck_plugins.sh` 与运行器自测；
 * 2. 运行器发现的 `tool/check_*` 与磁盘上的集合逐项一致（没有悄悄漏跑）；
 * 3. 新门禁若用了不认识的扩展名，运行器必须报错而不是静默跳过。
 *
 * 用法：node tool/check_gates_coverage.mjs
 */
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';
import { discoverGates } from './run_gates.mjs';

const TOOL_DIR = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(TOOL_DIR, '..');
const WORKFLOW = join(ROOT, '.github', 'workflows', 'gates.yml');

let ok = 0;
const fails = [];
function check(label, condition, detail) {
  if (condition) {
    ok += 1;
    return;
  }
  fails.push(detail === undefined ? label : `${label} —— ${detail}`);
}

// ── 1) 工作流静态检查（只认命令行，不认注释）────────────────────────────
function liveWorkflow(text) {
  return text
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line.length > 0 && !line.startsWith('#'))
    .join('\n');
}

function workflowProblems(text) {
  const live = liveWorkflow(text);
  const problems = [];
  if (!/(?:^|\n)[^\n]*\bnode tool\/run_gates\.mjs\b/.test(live)) {
    problems.push('缺少全量门禁运行器 node tool/run_gates.mjs');
  }
  if (!/(?:^|\n)[^\n]*\bflutter analyze\b/.test(live)) {
    problems.push('缺少 flutter analyze');
  }
  if (!/(?:^|\n)[^\n]*tool\/typecheck_plugins\.sh\b/.test(live)) {
    problems.push('缺少 tool/typecheck_plugins.sh');
  }
  if (!/(?:^|\n)[^\n]*node --test test\/run_gates_test\.mjs\b/.test(live)) {
    problems.push('缺少门禁运行器自测 node --test test/run_gates_test.mjs');
  }
  return problems;
}

check('gates.yml 存在', existsSync(WORKFLOW));
const workflowText = existsSync(WORKFLOW) ? readFileSync(WORKFLOW, 'utf8') : '';
const problems = workflowProblems(workflowText);
check(
  'gates.yml 覆盖全量门禁、静态分析、插件类型自检与运行器自测',
  problems.length === 0,
  problems.join('；'),
);

// 反证：把 flutter analyze 删掉（即使写进注释）必须判红。
const withoutAnalyze = workflowText
  .split(/\r?\n/)
  .map((line) => (line.includes('flutter analyze') ? '# flutter analyze' : line))
  .join('\n');
check(
  '反证：注释里的 flutter analyze 不算执行',
  workflowProblems(withoutAnalyze).some((line) => line.includes('flutter analyze')),
);

// ── 2) 自动发现覆盖磁盘上全部 check_* ───────────────────────────────────
const onDisk = readdirSync(TOOL_DIR, { withFileTypes: true })
  .filter((entry) => entry.isFile() && entry.name.startsWith('check_'))
  .map((entry) => entry.name)
  .sort();
const discovered = discoverGates(TOOL_DIR).map((gate) => gate.name);
check(
  '运行器发现的门禁与 tool/check_* 逐项一致',
  JSON.stringify(discovered) === JSON.stringify(onDisk),
  `磁盘 ${onDisk.length} 道，发现 ${discovered.length} 道`,
);
check(
  '覆盖门禁自身也在运行器名单里（不会绕过自己）',
  discovered.includes('check_gates_coverage.mjs'),
);
check('运行器名单非空且按名称排序', discovered.length > 0 && discovered.every((name, i) => i === 0 || discovered[i - 1] < name));

// CLI 的 --list 必须与模块发现结果一致（避免只靠导出函数自证）。
const listed = spawnSync(process.execPath, ['tool/run_gates.mjs', '--list'], {
  cwd: ROOT,
  encoding: 'utf8',
});
const listedNames = (listed.stdout ?? '').split(/\r?\n/).filter(Boolean);
check('CLI --list 退出码为 0', listed.status === 0, (listed.stderr ?? '').trim());
check('CLI --list 输出与发现结果一致', JSON.stringify(listedNames) === JSON.stringify(discovered));

// ── 3) 负向探针：不认识的扩展名不能静默跳过 ──────────────────────────────
const probeDir = mkdtempSync(join(tmpdir(), 'ondra-gates-probe-'));
try {
  writeFileSync(join(probeDir, 'check_known.mjs'), "console.log('OK');\n");
  writeFileSync(join(probeDir, 'check_future.ts'), "console.log('OK');\n");
  let error = null;
  try {
    discoverGates(probeDir);
  } catch (e) {
    error = e;
  }
  check(
    '反证：未支持扩展名 check_future.ts 会让运行器报错',
    error !== null && String(error.message).includes('check_future.ts'),
    error === null ? '被静默跳过' : String(error.message),
  );
} finally {
  rmSync(probeDir, { recursive: true, force: true });
}

if (fails.length > 0) {
  console.error(`FAIL 门禁覆盖门禁（${fails.length} 项失败 / ${ok} 项通过）`);
  for (const line of fails) console.error(`  · ${line}`);
  process.exit(1);
}
console.log(`OK 门禁覆盖门禁通过（${ok} 项断言：全量运行器、flutter analyze、${discovered.length} 道 check_* 全发现、未支持扩展名报错）`);
