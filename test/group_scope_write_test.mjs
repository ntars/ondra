import assert from 'node:assert/strict';
import { test } from 'node:test';
import { DatabaseSync } from 'node:sqlite';
import { SqliteStore } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-store-sqlite/lib/port.js';
import { MemoryRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/repository.js';
import { completeConfig as memorySettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/settings.js';
import { MemoryExtractor } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-extract/lib/service.js';
import { completeConfig as extractSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-extract/lib/settings.js';
import { DedupeRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-dedupe/lib/service.js';
import { completeConfig as dedupeSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-dedupe/lib/settings.js';
import { apply as intake } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-intake/lib/index.js';
import { RecallRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/service.js';
import { completeConfig as recallSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/settings.js';
import { Injection } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/service.js';
import { completeConfig as injectSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/settings.js';
import { recordVisible } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/scope.js';

const NOW = Date.UTC(2026, 11, 7, 8, 0, 0);
const log = { info() {}, warn() {}, error() {}, debug() {} };
const candidate = (text, quote) => ({
  text, subject: 'user', category: 'event', kind: 'episode',
  evidence: [{ quote, messageIndex: 0, source: 'USER' }],
});

function rig(t, { allowGroup = false, dedupe = true, answer, prospective } = {}) {
  const db = new DatabaseSync(':memory:');
  const store = new SqliteStore(db, ':memory:', ':memory:', {}, true);
  t.after(() => store.close());
  let at = NOW;
  const now = () => at;
  const requests = [];
  const core = new MemoryRepository(store, memorySettings({}), log, now, {});
  assert.deepEqual(core.ensure(), []);
  const extract = new MemoryExtractor({
    core: () => core,
    settings: extractSettings({ allowGroup, maxInputChars: 500 }),
    log, now,
    gateway: () => ({
      available: true,
      async complete(input) {
        requests.push(input);
        const value = answer ? await answer(input, requests.length) : { facts: [] };
        return { text: typeof value === 'string' ? value : JSON.stringify(value) };
      },
    }),
  });
  const dedupeRepo = dedupe ? new DedupeRepository(core, dedupeSettings({}), log, now) : undefined;
  const services = new Map([
    ['ondra-memory-core', core],
    ['ondra-memory-extract', extract],
  ]);
  if (dedupeRepo) services.set('ondra-memory-dedupe', dedupeRepo);
  if (prospective) services.set('ondra-memory-prospective', prospective);
  let sessionListener;
  const ctx = {
    get: key => services.get(key),
    logger: () => log,
    effect: fn => fn(),
    on: (name, callback) => {
      if (name === 'session/event') sessionListener = callback;
      return () => {};
    },
    provide: (key, value) => { services.set(key, value); return () => {}; },
  };
  intake(ctx, { batchSize: 1, idleMinutes: 0, verbose: false });
  const intakeService = services.get('ondra-memory-intake');
  const recall = new RecallRepository(core, undefined, undefined, undefined, recallSettings({}), log, now, () => undefined);
  const pinned = [];
  const sources = new Proxy({
    audit: () => ({ available: true, pinned: () => pinned.map(id => ({ id })) }),
    core: () => core,
    recall: () => recall,
  }, { get: (target, key) => (key in target ? target[key] : () => undefined) });
  const injection = new Injection({ settings: injectSettings({}), log, sources, now });
  let seq = 0;
  async function say(text, options = {}) {
    at += 5000;
    return intakeService.ingest({
      turnId: 't' + (++seq), at,
      historyOwner: { personaId: core.ownerKey, sessionId: options.sessionId ?? 'room' },
      lines: [{ role: 'user', text }],
      ...(options.turn ?? {}),
    }, 5000);
  }
  async function sessionExchange(text, session, reply = '好。') {
    at += 5000;
    const messageId = 'm-' + (++seq);
    sessionListener(session, { type: 'user/message', time: at, data: {
      role: 'user', id: messageId, source: { kind: 'user' }, content: [{ type: 'text', text }],
    } });
    sessionListener(session, { type: 'assistant/message', time: at, data: {
      role: 'assistant', source: { kind: 'model' }, content: [{ type: 'text', text: reply }],
    } });
    sessionListener(session, { type: 'turn/end', time: at, data: { turn: seq, reason: { kind: 'completed' } } });
    await new Promise(resolve => setTimeout(resolve, 5));
  }
  return { core, extract, dedupe: dedupeRepo, intake: intakeService, recall, injection, pinned, requests, say, sessionExchange, now };
}

test('群会话提炼事实落 group:<id>，非群落 private，群窗口只回看本群', async t => {
  const h = rig(t, {
    allowGroup: true,
    dedupe: false,
    answer: input => {
      const body = input.messages[0].content;
      const quote = body.includes('甲群约定') ? '甲群约定周六爬山'
        : body.includes('乙群约定') ? '乙群约定周日看展'
          : '用户在私聊里说怕高';
      return { facts: [candidate(quote, quote)] };
    },
  });
  await h.say('甲群约定周六爬山', { turn: { threadKey: 'qq:bot:group:A#u1' } });
  await h.say('乙群约定周日看展', { turn: { chatType: 'group', chatId: 'B' } });
  await h.say('用户在私聊里说怕高', { turn: { chatType: 'private', chatId: 'u1' } });

  const rows = h.core.listFacts({ state: 'active', limit: 20 });
  const byText = text => rows.find(row => row.text.includes(text));
  const a = byText('甲群约定');
  const b = byText('乙群约定');
  const priv = byText('私聊');
  assert.equal(a?.scope, 'group');
  assert.equal(a?.scopeGroup, 'A');
  assert.equal(b?.scope, 'group');
  assert.equal(b?.scopeGroup, 'B');
  assert.equal(priv?.scope, 'private');
  assert.equal(priv?.scopeGroup, '');

  const render = (query, scope) => h.injection.render({
    query, at: h.now(), ...(scope === undefined ? {} : { scope }),
  }).text;
  const inA = render('约定', 'group:A');
  assert.match(inA, /甲群约定周六爬山/);
  assert.doesNotMatch(inA, /乙群约定周日看展/);
  const inB = render('约定', 'group:B');
  assert.match(inB, /乙群约定周日看展/);
  assert.doesNotMatch(inB, /甲群约定周六爬山/);
  const plain = render('约定');
  assert.doesNotMatch(plain, /甲群约定周六爬山|乙群约定周日看展/);
  assert.match(render('怕高', 'group:A'), /用户在私聊里说怕高/);

  assert.equal(recordVisible(a, 'group:A'), true);
  assert.equal(recordVisible(a, 'group:B'), false);
  assert.equal(recordVisible(a, undefined), false);
});

test('allowGroup=false 保持准入红线：群聊不提炼也不落 private', async t => {
  const h = rig(t, {
    allowGroup: false,
    dedupe: false,
    answer: () => ({ facts: [candidate('甲群约定周六爬山', '甲群约定周六爬山')] }),
  });
  const result = await h.say('甲群约定周六爬山', { turn: { chatType: 'group', chatId: 'A' } });
  assert.equal(result.facts, 0);
  assert.equal(h.requests.length, 0);
  assert.equal(h.core.countFacts(), 0);

  const direct = await h.extract.extract({
    turnId: 'direct-group', scope: 'group:A',
    messages: [{ role: 'user', text: '甲群约定周六爬山' }],
  });
  assert.equal(direct.ok, true);
  assert.equal(direct.written, 0);
  assert.equal(direct.facts.length, 0);
  assert.ok(direct.rejections.some(item => item.code === 'group-chatter'), JSON.stringify(direct.rejections));
  assert.equal(h.core.countFacts(), 0);
});

test('群 id 缺失/非法保守降级：不写万能 group、不静默落 private', async t => {
  const h = rig(t, {
    allowGroup: true,
    dedupe: false,
    answer: () => ({ facts: [candidate('甲群约定周六爬山', '甲群约定周六爬山')] }),
  });
  const cases = [
    { scope: 'group' },
    { scope: 'group', groupId: '' },
    { scope: 'group', groupId: '   ' },
    { scope: 'group:' },
    { scope: 'group:   ' },
    { chatType: 'group' },
    { chatType: 'group', chatId: '' },
    { threadKey: 'qq:bot:group:#u1' },
    { scope: 'private', groupId: 'A' },
  ];
  for (const [index, extra] of cases.entries()) {
    const result = await h.extract.extract({
      turnId: 'bad-' + index,
      messages: [{ role: 'user', text: '甲群约定周六爬山' }],
      ...extra,
    });
    assert.equal(result.ok, true, JSON.stringify(extra));
    assert.equal(result.written, 0, JSON.stringify(extra));
    assert.equal(result.facts.length, 0, JSON.stringify(extra));
    assert.ok(result.rejections.some(item => item.code === 'group-scope-invalid'),
      JSON.stringify({ extra, rejections: result.rejections }));
  }
  assert.equal(h.core.countFacts(), 0);

  const missing = h.core.addFact({ text: '缺群号写入', category: 'event', scope: 'group' });
  assert.equal(missing.scope, 'group');
  assert.equal(missing.scopeGroup, '');
  const blank = h.core.addFact({ text: '空白群号写入', category: 'event', scope: 'group', scopeGroup: '   ' });
  assert.equal(blank.scope, 'group');
  assert.equal(blank.scopeGroup, '');
  const conflict = h.core.addFact({ text: '冲突群号写入', category: 'event', scope: 'group', scopeGroup: 'A', chatId: 'group:B' });
  assert.equal(conflict.scope, 'group');
  assert.equal(conflict.scopeGroup, '');
  const valid = h.core.addFact({ text: '显式群号写入', category: 'event', scope: 'group', scopeGroup: 'A' });
  assert.equal(valid.scope, 'group');
  assert.equal(valid.scopeGroup, 'A');

  for (const row of [missing, blank, conflict]) {
    for (const window of [undefined, 'private', 'group:A', 'group:B']) {
      assert.equal(recordVisible(row, window), false, `${row.text} 在 ${String(window)} 可见`);
    }
  }
  assert.equal(recordVisible(valid, 'group:A'), true);
  assert.equal(recordVisible(valid, 'group:B'), false);
});

test('判重路径透传群 scope，跨群同文不合并，同群保持本群归属', async t => {
  const h = rig(t, {
    allowGroup: true,
    dedupe: true,
    answer: () => ({ facts: [candidate('甲群约定周六爬山', '甲群约定周六爬山')] }),
  });
  const seen = [];
  const settle = h.dedupe.settle.bind(h.dedupe);
  h.dedupe.settle = (request, retry) => {
    seen.push(request);
    return settle(request, retry);
  };
  await h.say('甲群约定周六爬山', { turn: { chatType: 'group', chatId: 'A' } });
  await h.say('甲群约定周六爬山', { turn: { chatType: 'group', chatId: 'B' } });
  await h.say('甲群约定周六爬山', { turn: { chatType: 'group', chatId: 'A' } });
  assert.ok(seen.length >= 3);
  assert.equal(seen[0].scope, 'group');
  assert.equal(seen[0].scopeGroup, 'A');
  assert.equal(seen[1].scopeGroup, 'B');

  const rows = h.core.listFacts({ state: 'active', limit: 20 });
  assert.equal(rows.length, 2, JSON.stringify(rows.map(row => [row.text, row.scope, row.scopeGroup])));
  assert.deepEqual(rows.map(row => [row.scope, row.scopeGroup]).sort(), [['group', 'A'], ['group', 'B']]);
});

test('群会话默认不采集承诺/待办；allowGroup=true 时承诺事实继承群 scope', async t => {
  const calls = { remember: [], todo: [] };
  const makeProspective = () => ({
    available: true,
    detect: () => [{ kind: 'promise', text: '明天提醒我交周报', explicit: true, dueAt: NOW + 86400000, timeWord: '明天' }],
    listTodos: () => [],
    dueForReminder: () => [],
    completeByText: () => {},
    remember: (text, options) => {
      calls.remember.push({ text, options });
      return { id: 'p-' + calls.remember.length };
    },
    addTodo: (text) => {
      calls.todo.push(text);
      return {};
    },
  });
  const denied = rig(t, {
    allowGroup: false,
    dedupe: false,
    answer: () => ({ facts: [candidate('甲群约定周六爬山', '甲群约定周六爬山')] }),
    prospective: makeProspective(),
  });
  await denied.say('明天提醒我交周报', { turn: { chatType: 'group', chatId: 'A' } });
  assert.equal(calls.remember.length, 0);
  assert.equal(calls.todo.length, 0);
  assert.equal(denied.core.countFacts(), 0);

  const allowed = rig(t, {
    allowGroup: true,
    dedupe: false,
    answer: () => ({ facts: [] }),
    prospective: makeProspective(),
  });
  await allowed.say('明天提醒我交周报', { turn: { chatType: 'group', chatId: 'A' } });
  assert.equal(calls.remember.length, 1);
  assert.equal(calls.remember[0].options.scope, 'group');
  assert.equal(calls.remember[0].options.scopeGroup, 'A');
  assert.equal(calls.todo.length, 0);
});

test('session/event 路径从 session 元数据解析群窗口并写入 group:<id>', async t => {
  const h = rig(t, {
    allowGroup: true,
    dedupe: false,
    answer: () => ({ facts: [candidate('甲群约定周六爬山', '甲群约定周六爬山')] }),
  });
  await h.sessionExchange('甲群约定周六爬山', {
    id: 'sess-group-a',
    metadata: { threadKey: 'qq:bot:group:G9#u1' },
  });
  const rows = h.core.listFacts({ state: 'active', limit: 20 });
  assert.equal(rows.length, 1);
  assert.equal(rows[0].scope, 'group');
  assert.equal(rows[0].scopeGroup, 'G9');
});
