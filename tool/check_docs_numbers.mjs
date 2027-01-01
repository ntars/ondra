#!/usr/bin/env node
/**
 * 文档数字一致性门禁：当前状态文档里的版本号、门禁数与测试数必须互相对得上，
 * 且门禁总数与磁盘上的真实门禁数量一致。
 *
 * 为什么需要：docs/release.md 一度还写着 148 道门禁 / 924 测试，
 * docs/design-notes.md 还停在 1.0.0+24，README.en.md 的测试数还是 814/4。
 * 数字靠手抄，每加一道门禁、一条测试或一次发版就会漂一次。
 *
 * 这里只做轻量静态核对（不运行 flutter test）：
 * 1. 当前状态文档提到门禁时，必须写清「通过 / 跳过 / 总道数」且相加正确；
 * 2. 总数与分类数量必须等于 `tool/check_*` 磁盘实况；
 * 3. 当前状态文档的测试数与版本号必须一致，并与 `pubspec.yaml` 对齐。
 *
 * 历史文档（CHANGELOG、docs/release-notes/、docs/layer-decoupling-report.md）
 * 记录当时的实测，不参与核对。
 *
 * 用法：node tool/check_docs_numbers.mjs
 */
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { dirname, extname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const TOOL_DIR = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(TOOL_DIR, '..');

const CURRENT_DOCS = [
  'README.md',
  'README.en.md',
  'docs/release.md',
  'docs/design-notes.md',
  'docs/platforms.md',
  'SECURITY.md',
];
const GATE_COUNT_DOCS = ['README.md', 'README.en.md', 'docs/release.md'];
const TEST_COUNT_DOCS = [
  'README.md',
  'README.en.md',
  'docs/release.md',
  'docs/design-notes.md',
];

let ok = 0;
const fails = [];
function check(label, condition, detail) {
  if (condition) {
    ok += 1;
    return;
  }
  fails.push(detail === undefined ? label : `${label} —— ${detail}`);
}

function escapeRegExp(value) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function actualGateCounts() {
  const counts = { js: 0, py: 0, sh: 0, dart: 0 };
  for (const entry of readdirSync(TOOL_DIR, { withFileTypes: true })) {
    if (!entry.isFile() || !entry.name.startsWith('check_')) continue;
    const ext = extname(entry.name).toLowerCase();
    if (ext === '.mjs' || ext === '.js') counts.js += 1;
    else if (ext === '.py') counts.py += 1;
    else if (ext === '.sh') counts.sh += 1;
    else if (ext === '.dart') counts.dart += 1;
  }
  return { ...counts, total: counts.js + counts.py + counts.sh + counts.dart };
}

function gateClaims(text) {
  const claims = [];
  const re =
    /(\d+)\s*(?:通过|passed)\s*\/\s*(\d+)\s*(?:跳过|skipped)\s*\/\s*(\d+)\s*(?:道门禁|gates)/gi;
  for (const m of text.matchAll(re)) {
    claims.push({
      passed: Number(m[1]),
      skipped: Number(m[2]),
      total: Number(m[3]),
      raw: m[0],
    });
  }
  return claims;
}

function gateBreakdowns(text) {
  const out = [];
  const re = /(\d+)\s*JS\s*\+\s*(\d+)\s*Python\s*\+\s*(\d+)\s*shell\s*\+\s*(\d+)\s*Dart/g;
  for (const m of text.matchAll(re)) {
    out.push({
      js: Number(m[1]),
      py: Number(m[2]),
      sh: Number(m[3]),
      dart: Number(m[4]),
      raw: m[0],
    });
  }
  return out;
}

function testClaims(text) {
  const claims = [];
  const normal =
    /(\d+)\s*(?:通过|pass)\s*\/\s*(\d+)\s*(?:跳过|skip)(?!\s*\/\s*\d+\s*(?:道门禁|gates))/gi;
  for (const m of text.matchAll(normal)) {
    claims.push({ passed: Number(m[1]), skipped: Number(m[2]), raw: m[0] });
  }
  const badge = /tests-(\d+)%20pass%20%2f%20(\d+)%20skip/gi;
  for (const m of text.matchAll(badge)) {
    claims.push({
      passed: Number(m[1]),
      skipped: Number(m[2]),
      raw: m[0],
      badge: true,
    });
  }
  return claims;
}

function validate({ docs, pubspec, versionDart, gates }) {
  const problems = [];
  const pub = /^version:\s*(\S+)\s*$/m.exec(pubspec);
  if (!pub) {
    problems.push('pubspec.yaml 找不到 version 行');
    return problems;
  }
  const full = pub[1];
  const base = full.split('+')[0];
  const majorMinor = base.split('.').slice(0, 2).join('.');
  const versionConst = new RegExp(
    `const\\s+String\\s+ondraVersion\\s*=\\s*'${escapeRegExp(base)}'`,
  );
  const buildConst = new RegExp(
    `const\\s+String\\s+ondraBuild\\s*=\\s*'${escapeRegExp(full.split('+')[1] ?? '')}'`,
  );
  if (!versionConst.test(versionDart) || !buildConst.test(versionDart)) {
    problems.push(`lib/app/version.dart 与 pubspec ${full} 不一致`);
  }

  // ── 门禁数：通过 / 跳过 / 总道数 ────────────────────────────────────
  for (const rel of GATE_COUNT_DOCS) {
    const text = docs[rel];
    const claims = gateClaims(text);
    if (claims.length === 0) {
      problems.push(`${rel} 没有写清「通过 / 跳过 / 总道数」`);
      continue;
    }
    for (const claim of claims) {
      if (claim.total !== gates.total) {
        problems.push(`${rel} 门禁总数写 ${claim.total}，磁盘实际 ${gates.total}`);
      }
      if (claim.passed + claim.skipped !== claim.total) {
        problems.push(
          `${rel} 门禁数相加不符：${claim.passed} + ${claim.skipped} != ${claim.total}`,
        );
      }
    }
    const breakdowns = gateBreakdowns(text);
    if (breakdowns.length === 0) {
      problems.push(`${rel} 没有写明门禁分类构成`);
    }
    for (const b of breakdowns) {
      if (
        b.js !== gates.js ||
        b.py !== gates.py ||
        b.sh !== gates.sh ||
        b.dart !== gates.dart ||
        b.js + b.py + b.sh + b.dart !== gates.total
      ) {
        problems.push(
          `${rel} 门禁构成写 ${b.js}/${b.py}/${b.sh}/${b.dart}，` +
            `磁盘实际 ${gates.js}/${gates.py}/${gates.sh}/${gates.dart}`,
        );
      }
    }
  }
  const gateTuples = new Set();
  for (const rel of GATE_COUNT_DOCS) {
    for (const claim of gateClaims(docs[rel])) {
      gateTuples.add(`${claim.passed}/${claim.skipped}/${claim.total}`);
    }
  }
  if (gateTuples.size > 1) {
    problems.push(`各文档门禁通过/跳过/总数不一致：${[...gateTuples].join('、')}`);
  }

  // ── 测试数：各文档必须一致 ──────────────────────────────────────────
  const testTuples = new Set();
  for (const rel of TEST_COUNT_DOCS) {
    const claims = testClaims(docs[rel]);
    if (claims.length === 0) {
      problems.push(`${rel} 没有写测试通过 / 跳过数`);
      continue;
    }
    for (const claim of claims) testTuples.add(`${claim.passed}/${claim.skipped}`);
  }
  if (testTuples.size > 1) {
    problems.push(`各文档测试通过/跳过数不一致：${[...testTuples].join('、')}`);
  }

  // ── 版本号：当前状态文档必须与 pubspec 对齐 ─────────────────────────
  if (!docs['README.md'].includes(`version-${base}`)) {
    problems.push(`README.md 版本徽章不是 ${base}`);
  }
  if (!docs['README.en.md'].includes(`version-${base}`)) {
    problems.push(`README.en.md 版本徽章不是 ${base}`);
  }
  if (
    !docs['docs/design-notes.md'].includes(`version: ${full}`) ||
    !docs['docs/design-notes.md'].includes(`ondraVersion = '${base}'`)
  ) {
    problems.push(
      `docs/design-notes.md 版本表未对齐 version: ${full} / ondraVersion = '${base}'`,
    );
  }
  if (!docs['docs/release.md'].includes(`\`${full}\``)) {
    problems.push(`docs/release.md 版本号未对齐 ${full}`);
  }
  if (!docs['docs/platforms.md'].includes(base)) {
    problems.push(`docs/platforms.md 未写当前版本 ${base}`);
  }
  if (
    !docs['SECURITY.md'].includes(`${majorMinor}.x`) ||
    !docs['SECURITY.md'].includes(`v${base}`)
  ) {
    problems.push(`SECURITY.md 支持版本未对齐 ${majorMinor}.x / v${base}`);
  }
  return problems;
}

const read = (rel) => readFileSync(join(ROOT, rel), 'utf8');
check('需要核对的当前状态文档和源文件都存在',
  [
    ...CURRENT_DOCS,
    'pubspec.yaml',
    'lib/app/version.dart',
  ].every((rel) => existsSync(join(ROOT, rel))),
);

const docs = Object.fromEntries(CURRENT_DOCS.map((rel) => [rel, read(rel)]));
const pubspec = read('pubspec.yaml');
const versionDart = read('lib/app/version.dart');
const gates = actualGateCounts();
check(
  '实际门禁数量可读且分类之和等于总数',
  gates.total > 0 && gates.total === gates.js + gates.py + gates.sh + gates.dart,
  JSON.stringify(gates),
);

const problems = validate({ docs, pubspec, versionDart, gates });
check(
  '当前状态文档的版本号、门禁数与测试数一致且与磁盘一致',
  problems.length === 0,
  problems.join('；'),
);

// ── 文档与实现的关键口径（2026-12-31 第十二轮审计补） ────────────────
// 这些句子写错时不会报错，只会让读者按错误路径排查：断点、设置落点、兼容性引用。
const chassis = read('lib/plugins/ondra-core/ondra-ui/ui/chassis.dart');
const profileConfig = read(
  'lib/plugins/ondra-core/ondra-ui/ondra-settings/ui/profile_config_io.dart',
);
const featuresDoc = read('docs/features.md');
const breakpoint = /constraints\.maxWidth\s*<\s*(\d+)/.exec(chassis)?.[1];
check(
  '平台文档的紧凑断点与 chassis.dart 一致',
  breakpoint != null &&
    docs['docs/platforms.md'].includes(`≥ ${breakpoint}`) &&
    docs['docs/platforms.md'].includes(`< ${breakpoint}`) &&
    docs['docs/platforms.md'].includes('lib/plugins/ondra-core/ondra-ui/ui/chassis.dart'),
  breakpoint == null
    ? 'chassis.dart 找不到紧凑断点'
    : `chassis.dart 断点 ${breakpoint}，platforms.md 未对齐`,
);
check(
  '设置落点文档写的是 cordis.patch.yml config 块而不是 settings.json',
  profileConfig.includes('profiles/ondra/cordis.patch.yml') &&
    docs['README.md'].includes('cordis.patch.yml') &&
    !docs['README.md'].includes('变化项写进 `~/.ondra/dsh/settings.json`') &&
    docs['docs/design-notes.md'].includes('writeProfileConfigFieldResult') &&
    !docs['docs/design-notes.md'].includes('`DshSettings.writeField` → `~/.ondra/dsh/settings.json`'),
);
check(
  'features.md 不引用不存在的 README.md:582 / §15.5 表',
  !featuresDoc.includes('README.md:582') &&
    !featuresDoc.includes('§15.5') &&
    featuresDoc.includes('docs/platforms.md'),
);

// 反证：改坏测试数、门禁总数或版本号，校验必须能报红。
const badTests = { ...docs };
badTests['README.en.md'] = badTests['README.en.md'].replace(
  /\d+(\s*pass\s*\/\s*)\d+(\s*skip)/i,
  '814$1 4$2',
);
check(
  '反证：README.en 测试数落回旧值会判红',
  validate({ docs: badTests, pubspec, versionDart, gates }).some((p) =>
    p.includes('测试'),
  ),
);
const badGates = { ...docs };
badGates['docs/release.md'] = badGates['docs/release.md'].replace(
  /(\d+)(\s*通过\s*\/\s*\d+\s*跳过\s*\/\s*)\d+(\s*道门禁)/,
  (_m, p, mid, tail) => `${Number(p) + 1}${mid}${gates.total + 1}${tail}`,
);
check(
  '反证：docs/release.md 门禁总数写错会判红',
  validate({ docs: badGates, pubspec, versionDart, gates }).some((p) =>
    p.includes('门禁总数'),
  ),
);
const badVersion = { ...docs };
badVersion['docs/design-notes.md'] = badVersion['docs/design-notes.md'].replace(
  `version: ${pubspec.match(/^version:\s*(\S+)/m)[1]}`,
  'version: 1.0.0+24',
);
check(
  '反证：docs/design-notes.md 版本落后会判红',
  validate({ docs: badVersion, pubspec, versionDart, gates }).some((p) =>
    p.includes('版本'),
  ),
);

if (fails.length > 0) {
  console.error(`FAIL 文档数字门禁（${fails.length} 项失败 / ${ok} 项通过）`);
  for (const line of fails) console.error(`  · ${line}`);
  process.exit(1);
}
console.log(
  `OK 文档数字门禁通过（${ok} 项断言：版本 ${pubspec.match(/^version:\s*(\S+)/m)[1]}、` +
    `门禁 ${gates.total} 道 = ${gates.js} JS + ${gates.py} Python + ${gates.sh} shell + ${gates.dart} Dart、` +
    `测试数与当前状态文档一致，含三条反证）`,
);
