#!/usr/bin/env node
/**
 * 注入账归属门禁：每轮 `inject.*` 记账必须可归属到会话/角色，且不泄露正文或密钥。
 *
 * 为什么需要：时间线要按当前角色/会话严格过滤，只能依赖落盘记账里的稳定字段。
 * 这里直接跑真实 `Injection.render()` 与 `Dedupe.begin()`，确认：
 * 1. `inject.budget` 末尾带 `session=<token> persona=<token>`（旧格式向后兼容，只追加键）；
 * 2. 有值时写原标识，取不到时写 `-`，不编造；空白/控制字符/`=` 被替换成 `_`；
 * 3. 日志里不出现查询正文、记忆正文或密钥；
 * 4. 去重路径把 `sessionId`/`personaId` 透传给注入装箱；
 * 5. prompt-inject 从 persona-core / persona-loader 与当前 session 解析标识；
 * 6. `inject.src` / `inject.drop` 行尾追加 `weight` / `via` / `score`，坏值/缺失写 `-`，
 *    通道名净化限长，且查询/正文/密钥仍不落盘。
 *
 * 用法：node tool/check_inject_attribution.mjs
 */
import { readFileSync } from 'node:fs';

const ONDRA = new URL('../plugin-profile/node_modules/@ondra', import.meta.url)
  .pathname.replace(/\/$/, '');
const fail = [];
const ok = [];
function check(label, condition, detail) {
  if (condition) ok.push(label);
  else fail.push(detail === undefined ? label : `${label} —— ${detail}`);
}

const { Injection } = await import(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/service.js`);
const { completeConfig: injectConfig } =
  await import(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/settings.js`);
const { Dedupe } =
  await import(`${ONDRA}/cordis-plugin-ondra-inject-dedupe/lib/service.js`);
const { completeConfig: dedupeConfig } =
  await import(`${ONDRA}/cordis-plugin-ondra-inject-dedupe/lib/settings.js`);

function formatLine(format, args) {
  let i = 0;
  return String(format).replace(/%[sd]/g, () => String(args[i++] ?? ''));
}

const lines = [];
const log = {
  info: (format, ...args) => lines.push(formatLine(format, args)),
  warn: () => {},
  error: () => {},
  debug: () => {},
};
const record = {
  id: 'f1',
  category: 'preference',
  text: '私密记忆正文-不能进日志',
  createdAt: 1700000000000,
  timesSaid: 1,
  revisions: 0,
  by: 'user',
  salience: 80,
};
const core = {
  available: true,
  getFact: () => record,
  canRecall: () => true,
  listFacts: () => [],
  originOf: () => undefined,
  recentTimeline: () => [],
  dueForResurfacing: () => [],
};
const baseSources = {
  audit: () => ({ available: true, pinned: () => [{ id: 'f1' }] }),
  core: () => core,
};
const sources = new Proxy(baseSources, {
  get: (target, key) => (key in target ? target[key] : () => undefined),
});
const injection = new Injection({
  settings: injectConfig({}),
  log,
  sources,
  now: () => 1700000000000,
});

const session = 'ondra-1700000000000000-1';
const persona = 'oh-jingjing';
const query = '请不要写进日志的查询-sk-secret-123';
injection.render({ query, sessionId: session, personaId: persona, at: 1700000000000 });

const budget = lines.find((line) => line.startsWith('inject.budget=')) ?? '';
check(
  '预算行保留旧字段并追加 session/persona',
  /^inject\.budget=\d+ entries=\d+ chars=\d+ dropped=\d+ over=(?:yes|no) session=\S+ persona=\S+$/.test(budget),
  budget,
);
check('预算行写入真实会话标识', budget.includes(`session=${session}`), budget);
check('预算行写入真实角色标识', budget.includes(`persona=${persona}`), budget);
check(
  '选入行只写 id 与元数据',
  lines.some((line) => line.startsWith('inject.src ') && line.includes('id=mem:f1')),
  lines.filter((line) => line.startsWith('inject.src ')).join(' | '),
);
const joined = lines.join('\n');
check('日志不包含查询正文', !joined.includes(query), '查询串被写进日志');
check('日志不包含记忆正文', !joined.includes(record.text), '记忆正文被写进日志');
check('日志不包含密钥样式字符串', !joined.includes('sk-secret-123'), '密钥样式字符串被写进日志');

// ── 取不到标识时写 `-`，不编造 ──────────────────────────────────────────
lines.length = 0;
injection.render({ query: '', at: 1700000000000 });
const bare = lines.find((line) => line.startsWith('inject.budget=')) ?? '';
check('缺少会话/角色时预算行写 -', / session=- persona=-$/.test(bare), bare);

// ── 标识 token 清理：空白、控制字符、等号 → 下划线，限长 128 ─────────────
lines.length = 0;
injection.render({
  query: '',
  sessionId: 'bad id=1\nnext',
  personaId: '角色=坏人',
  at: 1700000000000,
});
const weird = lines.find((line) => line.startsWith('inject.budget=')) ?? '';
const match = /\bsession=(\S+) persona=(\S+)$/.exec(weird);
check(
  '标识里的空白/等号/换行被规范化',
  match !== null && match[1] === 'bad_id_1_next' && match[2] === '角色_坏人',
  weird,
);
lines.length = 0;
injection.render({
  query: '',
  sessionId: 'x'.repeat(300),
  at: 1700000000000,
});
const long = lines.find((line) => line.startsWith('inject.budget=')) ?? '';
const longToken = / session=(\S+)/.exec(long)?.[1] ?? '';
check('标识 token 截断到 128 字符', longToken.length === 128, String(longToken.length));

// ── 去重路径透传标识（否则真实聊天里 render 收不到）──────────────────────
const renders = [];
const fakeInject = {
  available: true,
  render: (request) => {
    renders.push(request);
    return {
      text: 'memory',
      chars: 6,
      plan: {
        ids: ['mem:m1'],
        digest: 'd',
        dropped: [],
        suppressed: [],
        overBudget: false,
      },
    };
  },
};
const dedupe = new Dedupe({
  settings: dedupeConfig({ enable: true }),
  log: { info() {}, warn() {}, debug() {} },
  sources: { inject: () => fakeInject, dialogue: () => undefined },
  now: () => 1700000000000,
});
dedupe.begin({
  conversationId: 'conv-1',
  sessionId: 'session-1',
  personaId: 'persona-1',
  query: 'x',
  userTurn: true,
});
check(
  '去重路径把 sessionId 透传给注入装箱',
  renders.at(-1)?.sessionId === 'session-1',
  JSON.stringify({ sessionId: renders.at(-1)?.sessionId }),
);
check(
  '去重路径把 personaId 透传给注入装箱',
  renders.at(-1)?.personaId === 'persona-1',
  JSON.stringify({ personaId: renders.at(-1)?.personaId }),
);

// ── 接线判据：prompt-inject 解析当前角色/会话并传给 render/begin ─────────
const indexSource = readFileSync(
  `${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/index.js`,
  'utf8',
);
const serviceSource = readFileSync(
  `${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/service.js`,
  'utf8',
);
const dedupeSource = readFileSync(
  `${ONDRA}/cordis-plugin-ondra-inject-dedupe/lib/service.js`,
  'utf8',
);
check(
  'prompt-inject 从 persona-core 解析当前角色',
  indexSource.includes("ctx.get('ondra-persona-core')") && indexSource.includes('resolveId'),
  '没有 persona-core 解析',
);
check(
  'prompt-inject 有 persona-loader 回退',
  indexSource.includes("ctx.get('ondra-persona-loader')") && indexSource.includes('active'),
  '没有 persona-loader 回退',
);
check(
  'prompt-inject 把会话/角色传给 render 与 begin',
  indexSource.includes('sessionId: conversationId') &&
    /dedupe\.begin\(\{[^}]*personaId/.test(indexSource),
  '调用点未透传标识',
);
check(
  '去重服务透传 request.sessionId / request.personaId',
  dedupeSource.includes('request?.sessionId') && dedupeSource.includes('request?.personaId'),
  '去重服务未透传标识',
);
check(
  '预算日志格式包含 session=%s persona=%s',
  serviceSource.includes('over=%s session=%s persona=%s'),
  '预算日志格式未追加字段',
);

// ── 逐条打分与召回路径（只追加在 src/drop 行尾，旧字段顺序不变）─────────
function factOf(id, category = 'event') {
  return {
    id,
    category,
    text: `私密记忆正文-${id}-不能进日志`,
    createdAt: 1700000000000,
    timesSaid: 1,
    revisions: 0,
    by: 'model',
    salience: 80,
  };
}

function recallSources({ records, hits, pinned = [], pool }) {
  const base = {
    audit: () => ({ available: true, pinned: () => pinned.map((id) => ({ id })) }),
    core: () => ({
      available: true,
      getFact: (id) => records.get(id),
      canRecall: () => true,
      listFacts: () => [],
      originOf: () => undefined,
      recentTimeline: () => [],
      dueForResurfacing: () => [],
    }),
    recall: () => ({
      available: true,
      search: () => ({ ok: true, hits }),
      isPastResult: () => false,
      displayOf: () => undefined,
    }),
    ...(pool === undefined ? {} : { pool: () => pool }),
  };
  return new Proxy(base, {
    get: (target, key) => (key in target ? target[key] : () => undefined),
  });
}

function renderWith({ settings, sources: src, request = {} }) {
  lines.length = 0;
  const instance = new Injection({
    settings: injectConfig(settings),
    log,
    sources: src,
    now: () => 1700000000000,
  });
  return instance.render({
    query: '请不要写进日志的查询-sk-secret-recall-456',
    at: 1700000000000,
    ...request,
  });
}

const records = new Map([
  ['f1', factOf('f1')],
  ['f2', factOf('f2')],
  ['p1', factOf('p1', 'person')],
  ['p2', factOf('p2', 'person')],
]);
const f1Hit = {
  id: 'f1',
  category: 'event',
  score: 0.032787,
  paths: [
    { channel: 'bigram', rank: 1, raw: 4.2, rrf: 0.016393 },
    { channel: 'graph', rank: 2, raw: 1, rrf: 0.016394 },
    { channel: 'bigram', rank: 3, raw: 2, rrf: 0.016393 },
  ],
};

// 1) 选入行：召回条目带 weight/via/score；非召回钉住条目 via/score 写 `-`
renderWith({
  settings: {},
  sources: recallSources({ records, hits: [f1Hit], pinned: ['f2'] }),
});
const recallSrc = lines.find((line) => line.startsWith('inject.src ') && line.includes('id=mem:f1 ')) ?? '';
check(
  '选入行保留旧字段并在末尾追加 weight/via/score',
  /^inject\.src id=mem:f1 block=recall lib=memory_fact by=model chars=\d+ weight=500 via=bigram:graph score=0\.032787$/.test(recallSrc),
  recallSrc,
);
const pinnedSrc = lines.find((line) => line.startsWith('inject.src ') && line.includes('id=mem:f2 ')) ?? '';
check(
  '非召回条目的权重与缺失召回路径写 -',
  /^inject\.src id=mem:f2 block=pinned lib=memory_fact by=model chars=\d+ weight=1100 via=- score=-$/.test(pinnedSrc),
  pinnedSrc,
);
const recallJoined = lines.join('\n');
check('召回日志不包含查询正文', !recallJoined.includes('sk-secret-recall-456'), '查询串被写进日志');
check('召回日志不包含记忆正文', !recallJoined.includes('私密记忆正文'), '记忆正文被写进日志');
check('召回日志不包含密钥样式字符串', !recallJoined.includes('sk-secret'), '密钥样式字符串被写进日志');

// 2) over-budget drop 也带权重与召回路径
renderWith({
  settings: { budgetChars: 10 },
  sources: recallSources({ records, hits: [f1Hit] }),
});
const overDrop = lines.find((line) => line.startsWith('inject.drop ')) ?? '';
check(
  'over-budget 未装入行带 weight/via/score',
  /^inject\.drop id=mem:f1 block=recall chars=\d+ reason=over-budget weight=500 via=bigram:graph score=0\.032787$/.test(overDrop),
  overDrop,
);

// 3) block-cap drop 也带权重与召回路径
renderWith({
  settings: { maxPersons: 1 },
  sources: recallSources({
    records,
    hits: [
      { id: 'p1', category: 'person', score: 0.02, paths: [{ channel: 'bigram', rank: 1 }], factors: { importance: 1 } },
      { id: 'p2', category: 'person', score: 0.016, paths: [{ channel: 'bigram', rank: 2 }], factors: { importance: 1 } },
    ],
  }),
});
const capDrop = lines.find((line) => line.startsWith('inject.drop ') && line.includes('reason=block-cap')) ?? '';
check(
  'block-cap 未装入行带 weight/via/score',
  /^inject\.drop id=mem:p2 block=persons chars=\d+ reason=block-cap weight=599 via=bigram score=0\.016$/.test(capDrop),
  capDrop,
);

// 4) pool-denied（guard）drop 也带权重与召回路径
renderWith({
  settings: {},
  sources: recallSources({
    records,
    hits: [f1Hit],
    pool: { available: true, eligibleForInjection: () => ({ eligible: false }) },
  }),
});
const poolDrop = lines.find((line) => line.startsWith('inject.drop ')) ?? '';
check(
  'pool-denied 未装入行带 weight/via/score',
  /^inject\.drop id=mem:f1 block=recall chars=\d+ reason=pool-denied weight=500 via=bigram:graph score=0\.032787$/.test(poolDrop),
  poolDrop,
);

// 5) 坏值/缺失/通道名净化与限长
renderWith({
  settings: {},
  sources: recallSources({
    records,
    hits: [
      {
        id: 'f1',
        category: 'event',
        score: Number.NaN,
        paths: [
          { channel: 'bad channel=1\nnext', rank: 1 },
          { channel: 'graph', rank: 2 },
          { channel: 123, rank: 3 },
          { channel: 'z'.repeat(100), rank: 4 },
        ],
      },
      { id: 'f2', category: 'event', paths: [] },
    ],
  }),
});
const badSrc = lines.find((line) => line.startsWith('inject.src ') && line.includes('id=mem:f1 ')) ?? '';
check(
  '坏分数写 -，通道名净化并限长',
  /^inject\.src id=mem:f1 block=recall lib=memory_fact by=model chars=\d+ weight=500 via=bad_channel_1_next:graph:z{24} score=-$/.test(badSrc),
  badSrc,
);
const missingSrc = lines.find((line) => line.startsWith('inject.src ') && line.includes('id=mem:f2 ')) ?? '';
check(
  '缺失 paths/score 的召回条目写 - 而不是编造',
  /^inject\.src id=mem:f2 block=recall lib=memory_fact by=model chars=\d+ weight=499 via=- score=-$/.test(missingSrc),
  missingSrc,
);
check(
  '净化后的日志仍是一行一条且不含原始通道脏值',
  lines.every((line) => !line.includes('\n')) && !lines.join('\n').includes('bad channel'),
  lines.join(' | '),
);

if (fail.length > 0) {
  console.error(`FAIL 注入账归属门禁（${fail.length} 项不合规 / ${ok.length} 项通过）`);
  for (const line of fail) console.error(`  · ${line}`);
  process.exit(1);
}
console.log(
  `OK 注入账归属门禁通过（${ok.length} 项断言：预算行带 session/persona、缺失写 -、标识净化、正文/密钥不入账、去重透传、接线在位、逐条权重/召回路径/融合分与坏值净化）`,
);
