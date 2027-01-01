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
 *    通道名净化限长，且查询/正文/密钥仍不落盘；
 * 7. 行尾继续追加逐通道路径 `paths`、五因子 `fac`、注入分 `inject` 与六因子 `ifac`：
 *    旧字段顺序不变、缺失/坏值写 `-`、通道去重/净化/限长、因子数量固定、不泄露正文或密钥。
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
  '选入行保留旧字段并在末尾追加 weight/via/score 与路径/因子字段',
  /^inject\.src id=mem:f1 block=recall lib=memory_fact by=model chars=\d+ weight=500 via=bigram:graph score=0\.032787 paths=bigram:1:4\.2:0\.016393\|graph:2:1:0\.016394 fac=-,-,-,-,- inject=- ifac=-,-,-,-,-,-$/.test(recallSrc),
  recallSrc,
);
const pinnedSrc = lines.find((line) => line.startsWith('inject.src ') && line.includes('id=mem:f2 ')) ?? '';
check(
  '非召回条目的权重与缺失召回路径/因子写 -',
  /^inject\.src id=mem:f2 block=pinned lib=memory_fact by=model chars=\d+ weight=1100 via=- score=- paths=- fac=-,-,-,-,- inject=- ifac=-,-,-,-,-,-$/.test(pinnedSrc),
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
  'over-budget 未装入行带 weight/via/score 与路径/因子字段',
  /^inject\.drop id=mem:f1 block=recall chars=\d+ reason=over-budget weight=500 via=bigram:graph score=0\.032787 paths=bigram:1:4\.2:0\.016393\|graph:2:1:0\.016394 fac=-,-,-,-,- inject=- ifac=-,-,-,-,-,-$/.test(overDrop),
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
  'block-cap 未装入行带 weight/via/score 与路径/因子字段',
  /^inject\.drop id=mem:p2 block=persons chars=\d+ reason=block-cap weight=599 via=bigram score=0\.016 paths=bigram:2:-:- fac=-,-,-,1,- inject=- ifac=-,-,-,-,-,-$/.test(capDrop),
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
  'pool-denied 未装入行带 weight/via/score 与路径/因子字段',
  /^inject\.drop id=mem:f1 block=recall chars=\d+ reason=pool-denied weight=500 via=bigram:graph score=0\.032787 paths=bigram:1:4\.2:0\.016393\|graph:2:1:0\.016394 fac=-,-,-,-,- inject=- ifac=-,-,-,-,-,-$/.test(poolDrop),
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
  /^inject\.src id=mem:f1 block=recall lib=memory_fact by=model chars=\d+ weight=500 via=bad_channel_1_next:graph:z{24} score=- paths=bad_channel_1_next:1:-:-\|graph:2:-:-\|z{24}:4:-:- fac=-,-,-,-,- inject=- ifac=-,-,-,-,-,-$/.test(badSrc),
  badSrc,
);
const missingSrc = lines.find((line) => line.startsWith('inject.src ') && line.includes('id=mem:f2 ')) ?? '';
check(
  '缺失 paths/score 的召回条目写 - 而不是编造',
  /^inject\.src id=mem:f2 block=recall lib=memory_fact by=model chars=\d+ weight=499 via=- score=- paths=- fac=-,-,-,-,- inject=- ifac=-,-,-,-,-,-$/.test(missingSrc),
  missingSrc,
);
check(
  '净化后的日志仍是一行一条且不含原始通道脏值',
  lines.every((line) => !line.includes('\n')) && !lines.join('\n').includes('bad channel'),
  lines.join(' | '),
);

// ── 逐通道 rank/raw/rrf 与五/六因子（继续只追加在行尾）─────────────────
const fullHit = {
  id: 'f1',
  category: 'event',
  score: 0.045,
  paths: [
    { channel: 'bigram', rank: 1, raw: 5.5, rrf: 0.016393 },
    { channel: 'graph', rank: 2, raw: 0.75, rrf: 0.016129 },
  ],
  factors: { semantic: null, keyword: 0.5, graph: 0.25, importance: 0.8, freshness: 0.9 },
  inject: 0.0123456,
  injectFactors: { wLayer: 0.4, matchPath: 0.045, decayShort: 1, cooldown: 0.3, mood: 1.3, ctx: 1.5 },
};
renderWith({
  settings: {},
  sources: recallSources({ records, hits: [fullHit] }),
});
const fullSrc = lines.find((line) => line.startsWith('inject.src ') && line.includes('id=mem:f1 ')) ?? '';
check(
  '逐通道路径与五/六因子按固定顺序追加',
  /^inject\.src id=mem:f1 block=recall lib=memory_fact by=model chars=\d+ weight=500 via=bigram:graph score=0\.045 paths=bigram:1:5\.5:0\.016393\|graph:2:0\.75:0\.016129 fac=-,0\.5,0\.25,0\.8,0\.9 inject=0\.012346 ifac=0\.4,0\.045,1,0\.3,1\.3,1\.5$/.test(fullSrc),
  fullSrc,
);
const orderKeys = ['weight=', 'via=', 'score=', 'paths=', 'fac=', 'inject=', 'ifac='];
const orderPositions = orderKeys.map((key) => fullSrc.indexOf(` ${key}`));
check(
  '旧字段顺序不变且新字段只追加在行尾',
  orderPositions.every((pos, i) => pos > 0 && (i === 0 || pos > orderPositions[i - 1])),
  JSON.stringify(orderPositions),
);
const facToken = / fac=([^ ]+)/.exec(fullSrc)?.[1] ?? '';
const ifacToken = / ifac=([^ ]+)/.exec(fullSrc)?.[1] ?? '';
check(
  '五因子固定 5 项、六因子固定 6 项',
  facToken.split(',').length === 5 && ifacToken.split(',').length === 6,
  `${facToken} / ${ifacToken}`,
);

// over-budget 未装入行同样带路径与因子明细
renderWith({
  settings: { budgetChars: 10 },
  sources: recallSources({ records, hits: [fullHit] }),
});
const fullDrop = lines.find((line) => line.startsWith('inject.drop ')) ?? '';
check(
  'over-budget 未装入行同样落盘路径与五/六因子',
  /^inject\.drop id=mem:f1 block=recall chars=\d+ reason=over-budget weight=500 via=bigram:graph score=0\.045 paths=bigram:1:5\.5:0\.016393\|graph:2:0\.75:0\.016129 fac=-,0\.5,0\.25,0\.8,0\.9 inject=0\.012346 ifac=0\.4,0\.045,1,0\.3,1\.3,1\.5$/.test(fullDrop),
  fullDrop,
);

// 坏值/缺失/非数字一律写 -，字符串因子不落盘
const secretFactor = 'sk-secret-factor-789';
renderWith({
  settings: {},
  sources: recallSources({
    records,
    hits: [
      {
        id: 'f1',
        category: 'event',
        score: Infinity,
        paths: [
          { channel: 'graph', rank: '1', raw: NaN, rrf: Infinity },
          { channel: 'bigram', rank: 2, raw: 3, rrf: 0.1 },
          { channel: '  bad:name=1\t\n ', rank: 3, raw: 4, rrf: 0.2 },
        ],
        factors: { semantic: secretFactor, keyword: NaN, graph: null, importance: Infinity, freshness: 0.7 },
        inject: NaN,
        injectFactors: { wLayer: 0.4, matchPath: secretFactor, decayShort: Infinity, cooldown: null, mood: 1.1, ctx: 1 },
      },
    ],
  }),
});
const weirdSrc = lines.find((line) => line.startsWith('inject.src ') && line.includes('id=mem:f1 ')) ?? '';
check(
  '路径与因子坏值/缺失写 -，非数字不落盘',
  /^inject\.src id=mem:f1 block=recall lib=memory_fact by=model chars=\d+ weight=500 via=graph:bigram:bad_name_1 score=- paths=graph:-:-:-\|bigram:2:3:0\.1\|bad_name_1:3:4:0\.2 fac=-,-,-,-,0\.7 inject=- ifac=0\.4,-,-,-,1\.1,1$/.test(weirdSrc),
  weirdSrc,
);
check(
  '因子里的坏字符串不进入日志',
  !lines.join('\n').includes(secretFactor),
  lines.join(' | '),
);

// 路径通道去重、最多 8 条、通道名限长 24 字符
const manyPaths = Array.from({ length: 10 }, (_, i) => ({
  channel: `ch${i + 1}`,
  rank: i + 1,
  raw: i + 1,
  rrf: 0.1,
}));
manyPaths.push({ channel: 'ch1', rank: 99, raw: 99, rrf: 0.99 });
renderWith({
  settings: {},
  sources: recallSources({
    records,
    hits: [{ id: 'f1', category: 'event', score: 0.01, paths: manyPaths }],
  }),
});
const cappedSrc = lines.find((line) => line.startsWith('inject.src ') && line.includes('id=mem:f1 ')) ?? '';
const expectedPaths = Array.from({ length: 8 }, (_, i) => `ch${i + 1}:${i + 1}:${i + 1}:0.1`).join('|');
check(
  '路径最多 8 条且同名通道去重',
  cappedSrc.includes(` paths=${expectedPaths} fac=`),
  cappedSrc,
);
check(
  '超过上限的通道与重复通道不落盘',
  !cappedSrc.includes('ch9:') && !cappedSrc.includes('ch10:') && !cappedSrc.includes(':99:99:'),
  cappedSrc,
);
renderWith({
  settings: {},
  sources: recallSources({
    records,
    hits: [
      {
        id: 'f1',
        category: 'event',
        score: 0.01,
        paths: [{ channel: 'q'.repeat(80), rank: 1, raw: 1, rrf: 0.1 }],
      },
    ],
  }),
});
const longChannelSrc = lines.find((line) => line.startsWith('inject.src ') && line.includes('id=mem:f1 ')) ?? '';
check(
  '路径通道名限长 24 字符',
  longChannelSrc.includes(` paths=${'q'.repeat(24)}:1:1:0.1 fac=`),
  longChannelSrc,
);
check(
  '路径与因子日志仍不包含查询、正文或密钥',
  !lines.join('\n').includes('sk-secret') &&
    !lines.join('\n').includes('私密记忆正文') &&
    !lines.join('\n').includes('请不要写进日志的查询'),
  lines.join(' | '),
);

if (fail.length > 0) {
  console.error(`FAIL 注入账归属门禁（${fail.length} 项不合规 / ${ok.length} 项通过）`);
  for (const line of fail) console.error(`  · ${line}`);
  process.exit(1);
}
console.log(
  `OK 注入账归属门禁通过（${ok.length} 项断言：预算行带 session/persona、缺失写 -、标识净化、正文/密钥不入账、去重透传、接线在位、逐条权重/召回路径/融合分、逐通道 rank/raw/rrf、五/六因子与坏值净化）`,
);
