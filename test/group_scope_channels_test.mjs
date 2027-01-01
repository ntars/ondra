import assert from 'node:assert/strict';
import { test } from 'node:test';
import { DatabaseSync } from 'node:sqlite';
import { SqliteStore } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-store-sqlite/lib/port.js';
import { MemoryRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/repository.js';
import { completeConfig as memorySettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/settings.js';
import { VectorRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-vector/lib/service.js';
import { EMBED_DIM } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-vector/lib/types.js';
import { RecognitionRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recognition/lib/service.js';
import { completeConfig as recognitionSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recognition/lib/settings.js';
import { HumanlikeRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-humanlike/lib/service.js';
import { completeConfig as humanlikeSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-humanlike/lib/settings.js';
import { ProspectiveRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/service.js';
import { completeConfig as prospectiveSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/settings.js';
import { RecallRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/service.js';
import { completeConfig as recallSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/settings.js';
import { probeVector, probeRecognition } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/external.js';
import { Injection } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/service.js';
import { completeConfig as injectSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/settings.js';
import { collect as collectReasons } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-proactive-reason/lib/collect.js';

const NOW = Date.UTC(2026, 11, 7, 8, 0, 0);
const HOUR = 3_600_000;
const DAY = 86_400_000;
const log = { info() {}, warn() {}, error() {}, debug() {} };

function makeCore(t) {
  const db = new DatabaseSync(':memory:');
  const store = new SqliteStore(db, ':memory:', ':memory:', {}, true);
  t.after(() => store.close());
  const core = new MemoryRepository(store, memorySettings({}), log, () => NOW, {});
  assert.deepEqual(core.ensure(), []);
  return { db, store, core };
}

test('向量索引包含群记录但按窗口 scope 过滤，持久化键与旧数据降级有说明', t => {
  const { core, store } = makeCore(t);
  const a = core.addFact({ text: '甲群约定周六爬山', category: 'event', scope: 'group', scopeGroup: 'A', salience: 80 });
  const b = core.addFact({ text: '乙群约定周日看展', category: 'event', scope: 'group', scopeGroup: 'B', salience: 80 });
  const priv = core.addFact({ text: '用户在私聊里约定周末看电影', category: 'event', scope: 'private', salience: 80 });
  const missing = core.addFact({ text: '缺群号旧群约定', category: 'event', scope: 'group', salience: 80 });

  const messages = [];
  const vectorLog = (level, message, ...args) => messages.push(`${level} ${message} ${args.join(' ')}`);
  const vector = new VectorRepository(core, store, 'literal', 3, true, vectorLog);
  const sync = vector.sync();
  assert.equal(sync.total, 3, '群 A / 群 B / 私聊进索引，缺群号旧群不进索引');
  assert.equal(vector.stats().docs, 3);
  assert.equal(vector.stats().legacyScoped, 0);

  const ids = hits => new Set(hits.map(hit => hit.id));
  const inDefault = ids(vector.search('约定', { limit: 20 }));
  assert.ok(inDefault.has(priv.id), '默认窗口看得到私聊记忆');
  assert.ok(!inDefault.has(a.id) && !inDefault.has(b.id) && !inDefault.has(missing.id), '默认窗口看不到任何群记忆');
  const inA = ids(vector.search('约定', { limit: 20, scope: 'group:A' }));
  assert.ok(inA.has(a.id) && inA.has(priv.id), '群 A 窗口看得到本群与默认三档');
  assert.ok(!inA.has(b.id) && !inA.has(missing.id), '群 A 窗口看不到乙群与缺群号旧群');
  const inB = ids(vector.search('约定', { limit: 20, scope: 'group:B' }));
  assert.ok(inB.has(b.id) && inB.has(priv.id), '群 B 窗口看得到本群与默认三档');
  assert.ok(!inB.has(a.id) && !inB.has(missing.id), '群 B 窗口看不到甲群与缺群号旧群');
  const limited = vector.search('约定', { limit: 1, scope: 'group:A' });
  assert.equal(limited.length, 1, 'limit 在 scope 过滤之后生效');
  assert.ok(inA.has(limited[0].id), 'limit 截出的命中仍属于本窗口');
  const hybridA = vector.hybridSearch('约定', { limit: 20, scope: 'group:A' });
  assert.ok(hybridA.some(hit => hit.id === a.id) && !hybridA.some(hit => hit.id === b.id), '混合路同样按窗口 scope 过滤');

  const rows = store.select('vector_doc', { where: [{ column: 'id', op: 'eq', value: a.id }], limit: 1 });
  assert.equal(rows[0]?.scope, 'group');
  assert.equal(rows[0]?.scope_group, 'A');
  const reloaded = new VectorRepository(core, store, 'literal', 3, true, vectorLog);
  assert.ok(reloaded.search('爬山', { limit: 20, scope: 'group:A' }).some(hit => hit.id === a.id), '重启后持久化索引仍按窗口隔离');
  assert.ok(!reloaded.search('爬山', { limit: 20 }).some(hit => hit.id === a.id), '重启后默认窗口仍看不到群记忆');

  // 旧库：vector_doc 没有 scope 列（上一版索引同步时跳过 group，老行全是默认三档）。
  const legacyDb = new DatabaseSync(':memory:');
  const legacyStore = new SqliteStore(legacyDb, ':memory:', ':memory:', {}, true);
  t.after(() => legacyStore.close());
  legacyDb.exec(`CREATE TABLE vector_doc (
    id TEXT PRIMARY KEY NOT NULL, text TEXT NOT NULL, fp TEXT NOT NULL,
    dim INTEGER NOT NULL, vec TEXT NOT NULL, updated INTEGER NOT NULL
  )`);
  legacyDb.prepare('INSERT INTO vector_doc (id,text,fp,dim,vec,updated) VALUES (?,?,?,?,?,?)')
    .run('old-doc', '旧索引里的约定', 'old-fp', EMBED_DIM, JSON.stringify(new Array(EMBED_DIM).fill(0)), NOW);
  const legacyLogs = [];
  const legacyLog = (level, message, ...args) => legacyLogs.push(`${level} ${message} ${args.join(' ')}`);
  const legacy = new VectorRepository(undefined, legacyStore, 'literal', 3, true, legacyLog);
  assert.equal(legacy.stats().docs, 1);
  assert.equal(legacy.stats().legacyScoped, 1);
  assert.ok(legacyLogs.some(line => line.includes('缺 scope') && line.includes('public')), '旧数据缺 scope 有明确降级日志');
  assert.ok(legacy.search('约定', { limit: 20 }).some(hit => hit.id === 'old-doc'), '旧数据按 public 降级，默认窗口仍可见');
  assert.ok(legacy.search('约定', { limit: 20, scope: 'group:A' }).some(hit => hit.id === 'old-doc'), '旧数据按既有口径在群窗口也按默认三档可见（旧索引本不含群记录）');
});

test('再认索引按窗口 scope 分键重建，群窗口可见本群、非群与跨群不可见，旧数据保守降级', t => {
  const { core } = makeCore(t);
  const a = core.addFact({ text: '甲群约定周六爬山', category: 'event', scope: 'group', scopeGroup: 'A', salience: 90 });
  const b = core.addFact({ text: '乙群约定周日看展', category: 'event', scope: 'group', scopeGroup: 'B', salience: 90 });
  const priv = core.addFact({ text: '用户在私聊里说怕高', category: 'person', scope: 'private', salience: 90 });
  const missing = core.addFact({ text: '缺群号旧群记录', category: 'event', scope: 'group', salience: 90 });
  const rec = new RecognitionRepository(core, undefined, recognitionSettings({ enable: true }), log, () => NOW);

  const defaultBlock = rec.indexBlock().text;
  assert.ok(defaultBlock.includes('怕高'), '默认窗口索引块含私聊');
  assert.ok(!defaultBlock.includes('爬山') && !defaultBlock.includes('看展') && !defaultBlock.includes('缺群号'), '默认窗口索引块不含群记忆');
  const blockA = rec.indexBlock({ scope: 'group:A' }).text;
  assert.ok(blockA.includes('爬山') && blockA.includes('怕高'), '群 A 索引块含本群与默认三档');
  assert.ok(!blockA.includes('看展') && !blockA.includes('缺群号'), '群 A 索引块不含乙群与缺群号旧群');
  const blockB = rec.indexBlock({ scope: 'group:B' }).text;
  assert.ok(blockB.includes('看展') && !blockB.includes('爬山'), '群 B 索引块只看本群');

  assert.ok(rec.search('爬山', { scope: 'group:A' }).some(hit => hit.id === a.id), '群 A 同步再认能认出本群事实');
  assert.ok(!rec.search('爬山', { scope: 'group:B' }).some(hit => hit.id === a.id), '群 B 再认认不出甲群事实');
  assert.ok(!rec.search('爬山').some(hit => hit.id === a.id), '默认窗口再认认不出群事实');
  assert.ok(rec.search('怕高', { scope: 'group:A' }).some(hit => hit.id === priv.id), '群窗口再认仍能认出默认三档');
  assert.ok(!rec.search('缺群号').some(hit => hit.id === missing.id), '缺群号旧群任何窗口都认不出');

  assert.equal(rec.indexState('group:A').key, 'group:A', '群 A 索引缓存键带 scope');
  assert.equal(rec.indexState('group:B').key, 'group:B', '群 B 索引缓存键带 scope');
  assert.equal(rec.stateOf(undefined).key, 'default', '默认窗口缓存键为 default');
  assert.ok(rec.stats().scopes >= 3, '甲群/乙群/默认各自持有独立索引状态');

  // 假内核模拟旧接口：listFacts 忽略 scopes 查询条件、记录缺 scope 或 scopeGroup。
  const queries = [];
  const records = [
    { id: 'a', text: '甲群约定爬山', category: 'event', createdAt: 1, salience: 80, scope: 'group', scopeGroup: 'A' },
    { id: 'b', text: '乙群约定看展', category: 'event', createdAt: 2, salience: 80, scope: 'group', scopeGroup: 'B' },
    { id: 'old', text: '旧数据约定', category: 'event', createdAt: 3, salience: 80, scope: '' },
    { id: 'legacy', text: '缺群号旧群', category: 'event', createdAt: 4, salience: 80, scope: 'group', scopeGroup: '' },
    { id: 'p', text: '私聊约定', category: 'event', createdAt: 5, salience: 80, scope: 'private' },
  ];
  const fakeCore = {
    available: true,
    indexKey: 'k',
    listFacts(query) {
      queries.push(query);
      return records;
    },
    countFacts(query) {
      const scopes = query?.scopes ?? [];
      return records.filter(record => scopes.includes(record.scope) ||
        (record.scope === 'group' && scopes.includes(`group:${record.scopeGroup}`))).length;
    },
    recallableIds(page) { return new Set(page.map(record => record.id)); },
  };
  const legacyRec = new RecognitionRepository(fakeCore, undefined, recognitionSettings({ enable: true }), log, () => NOW);
  const legacyA = legacyRec.indexBlock({ scope: 'group:A' }).text;
  assert.ok(queries.at(-1).scopes.includes('group:A') && !queries.at(-1).scopes.includes('group:B'), 'collect 把窗口白名单放进 listFacts 查询条件');
  assert.ok(legacyA.includes('甲群约定爬山') && legacyA.includes('旧数据约定') && legacyA.includes('私聊约定'), '群 A 索引含本群 + 旧数据 + 私聊');
  assert.ok(!legacyA.includes('乙群约定看展') && !legacyA.includes('缺群号旧群'), '群 A 索引不含乙群与缺群号旧群');
  assert.ok(legacyRec.search('旧数据', { scope: 'group:B' }).some(hit => hit.id === 'old'), '缺 scope 旧数据按 public 降级，在群窗口仍可见');
  assert.ok(!legacyRec.search('缺群号').some(hit => hit.id === 'legacy'), '缺群号旧群记录不按 public 漏出');
  assert.equal(rec.explain(b.id, '看展', { scope: 'group:A' }).found, false, '群 A 解释接口看不到乙群记录');
  assert.match(rec.explain(b.id, '看展', { scope: 'group:A' }).reason, /其他窗口/, '解释接口说明是窗口不可见');
});

test('固定回忆、勾起与联想按窗口 scope 过滤，群窗口可见本群与默认三档', t => {
  const { core } = makeCore(t);
  const a = core.addFact({ text: '甲群约定周六爬山', category: 'person', scope: 'group', scopeGroup: 'A', salience: 80, at: NOW - 5 * DAY });
  const b = core.addFact({ text: '乙群约定周日看展', category: 'person', scope: 'group', scopeGroup: 'B', salience: 80, at: NOW - 5 * DAY });
  const priv = core.addFact({ text: '用户在私聊里说怕高', category: 'person', scope: 'private', salience: 80, at: NOW - 5 * DAY });
  const trace = { persisted: false, bump() { return { missCount: 0 }; }, read() { return undefined; } };
  const settings = humanlikeSettings({ longTermBaseHours: 1, minStrength: 0.01, maxStrength: 1 });
  const human = new HumanlikeRepository(core, undefined, settings, trace, log, () => NOW);

  const poolIds = result => new Set(result.picked ? [result.picked.id] : []);
  const plain = human.dice({ at: NOW, random: () => 0 });
  assert.equal(plain.candidates, 1, '默认窗口固定回忆池只含默认三档');
  assert.ok(poolIds(plain).has(priv.id), '默认窗口固定回忆抽到私聊记忆');
  const diceA = human.dice({ at: NOW + 4 * DAY, scope: 'group:A', random: () => 0 });
  assert.equal(diceA.candidates, 2, '群 A 固定回忆池含本群 + 默认三档');
  assert.ok(diceA.picked && [a.id, priv.id].includes(diceA.picked.id), '群 A 固定回忆抽不到乙群记忆');
  const diceB = human.dice({ at: NOW + 8 * DAY, scope: 'group:B', random: () => 0 });
  assert.equal(diceB.candidates, 2, '群 B 固定回忆池含本群 + 默认三档');
  assert.ok(diceB.picked && [b.id, priv.id].includes(diceB.picked.id), '群 B 固定回忆抽不到甲群记忆');
  assert.equal(human.dice({ at: NOW + 12 * DAY, scope: 'group:', random: () => 0 }).candidates, 1, '空群 id 退回默认三档');

  const candidates = [
    { id: a.id, text: a.text },
    { id: b.id, text: b.text },
    { id: priv.id, text: priv.text },
  ];
  const cueA = human.cue({ text: '爬山', candidates, at: NOW, scope: 'group:A', random: () => 0 });
  assert.equal(cueA.best?.id, a.id, '群 A 勾起只评估本群候选');
  const cueB = human.cue({ text: '爬山', candidates, at: NOW, scope: 'group:B', random: () => 0 });
  assert.equal(cueB.best, null, '群 B 勾起看不到甲群候选');
  const cuePlain = human.cue({ text: '爬山', candidates, at: NOW, random: () => 0 });
  assert.equal(cuePlain.best, null, '默认窗口勾起看不到群候选');

  const edges = {
    [a.id]: [
      { id: b.id, via: a.id, relation: 'same_topic', weight: 0.9, score: 0.9 },
      { id: priv.id, via: a.id, relation: 'same_topic', weight: 0.8, score: 0.8 },
    ],
    [priv.id]: [
      { id: a.id, via: priv.id, relation: 'same_topic', weight: 0.8, score: 0.8 },
      { id: b.id, via: priv.id, relation: 'same_topic', weight: 0.8, score: 0.8 },
    ],
  };
  const graph = {
    available: true,
    diffuse(seeds, { allowStep }) {
      const rings = [];
      for (const seed of seeds) {
        const items = (edges[seed] ?? []).map(edge => ({ ...edge, ring: 1 })).filter(edge => allowStep(edge));
        if (items.length > 0) rings.push({ ring: 1, items });
      }
      return { rings };
    },
  };
  const rippler = new HumanlikeRepository(core, graph, settings, trace, log, () => NOW);
  const rippleA = rippler.ripple(a.id, { at: NOW, scope: 'group:A', maxRings: 1, sameTopicOnly: true });
  assert.ok(rippleA.items.some(item => item.id === priv.id), '群 A 联想可达默认三档节点');
  assert.ok(!rippleA.items.some(item => item.id === b.id), '群 A 联想不可达乙群节点');
  assert.deepEqual(rippler.ripple(a.id, { at: NOW, maxRings: 1, sameTopicOnly: true }).items, [], '默认窗口不能以群记忆为联想种子');
  assert.deepEqual(rippler.ripple(a.id, { at: NOW, scope: 'group:B', maxRings: 1, sameTopicOnly: true }).items, [], '乙群窗口不能以甲群记忆为种子');
  const rippleFromPrivate = rippler.ripple(priv.id, { at: NOW, scope: 'group:A', maxRings: 1, sameTopicOnly: true });
  assert.ok(rippleFromPrivate.items.some(item => item.id === a.id), '群 A 窗口从私聊种子可达本群节点');
  assert.ok(!rippleFromPrivate.items.some(item => item.id === b.id), '群 A 窗口从私聊种子不可达乙群节点');
});

test('群承诺与待办按窗口隔离：默认窗口不提醒不显示，跨群不可见，旧表补列保守降级', async t => {
  const { core, store } = makeCore(t);
  const repo = new ProspectiveRepository(store, core, prospectiveSettings({}), log, () => NOW, () => undefined);
  assert.equal(repo.ready(), true);

  const bodyA = '明天提醒我交甲群周报';
  const bodyB = '明天提醒我交乙群周报';
  const bodyP = '明天提醒我交私聊周报';
  const rawA = core.appendTurn({ turnId: 'ga', role: 'user', text: bodyA, at: NOW });
  const rawB = core.appendTurn({ turnId: 'gb', role: 'user', text: bodyB, at: NOW });
  const rawP = core.appendTurn({ turnId: 'gp', role: 'user', text: bodyP, at: NOW });
  const dueAt = NOW + HOUR;
  const pA = repo.remember(bodyA, { at: NOW, rawId: rawA.id, scope: 'group', scopeGroup: 'A', dueAt });
  const pB = repo.remember(bodyB, { at: NOW, rawId: rawB.id, scope: 'group', scopeGroup: 'B', dueAt });
  const pP = repo.remember(bodyP, { at: NOW, rawId: rawP.id, dueAt });
  const tA = repo.addTodo('甲群报表', NOW, { scope: 'group', scopeGroup: 'A' });
  const tB = repo.addTodo('乙群报表', NOW, { scope: 'group', scopeGroup: 'B' });
  const tP = repo.addTodo('私聊报表', NOW, {});
  const at = NOW + 2 * HOUR;

  const promiseRows = store.select('memory_promise', { limit: 20 });
  const rowA = promiseRows.find(row => row.id === pA.id);
  assert.equal(rowA?.scope, 'group');
  assert.equal(rowA?.scope_group, 'A');
  const todoRows = store.select('working_todo', { limit: 20 });
  assert.equal(todoRows.find(row => row.id === tA.id)?.scope, 'group');
  assert.equal(todoRows.find(row => row.id === tA.id)?.scope_group, 'A');

  assert.deepEqual(repo.listOpen(at).map(item => item.promise.text), [bodyP], '默认窗口只看到私聊承诺');
  assert.deepEqual(new Set(repo.listOpen(at, 'group:A').map(item => item.promise.text)), new Set([bodyA, bodyP]), '群 A 窗口看到本群 + 私聊');
  assert.deepEqual(new Set(repo.listOpen(at, 'group:B').map(item => item.promise.text)), new Set([bodyB, bodyP]), '群 B 窗口看到本群 + 私聊');
  assert.deepEqual(repo.listTodos().map(todo => todo.text), ['私聊报表'], '默认窗口只看到私聊待办');
  assert.deepEqual(new Set(repo.listTodos('group:A').map(todo => todo.text)), new Set(['甲群报表', '私聊报表']), '群 A 待办只含本群 + 私聊');
  assert.deepEqual(new Set(repo.listTodos('group:B').map(todo => todo.text)), new Set(['乙群报表', '私聊报表']), '群 B 待办只含本群 + 私聊');

  assert.deepEqual(repo.dueForReminder(at).map(item => item.promise.text), [bodyP], '默认窗口到期提醒不含群承诺');
  assert.deepEqual(new Set(repo.dueForReminder(at, 'group:A').map(item => item.promise.text)), new Set([bodyA, bodyP]), '群 A 到期提醒含本群');
  assert.deepEqual(new Set(repo.dueForReminder(at, 'group:B').map(item => item.promise.text)), new Set([bodyB, bodyP]), '群 B 到期提醒含本群');
  assert.equal(repo.promiseOf(pA.id), undefined, '默认窗口按 id 也取不到群承诺');
  assert.equal(repo.promiseOf(pA.id, 'group:A')?.text, bodyA);
  assert.equal(repo.promiseOf(pA.id, 'group:B'), undefined, '跨群按 id 取不到甲群承诺');
  assert.equal(repo.todoOf(tA.id), undefined, '默认窗口按 id 取不到群待办');
  assert.equal(repo.todoOf(tA.id, 'group:A')?.text, '甲群报表');
  assert.equal(repo.statusForFact(core.getFact(pA.factId).id), undefined, '默认窗口看不到群承诺状态');
  assert.match(repo.statusForFact(pA.factId, NOW + 30 * 60_000, 'group:A'), /待兑现/, '群 A 窗口看得到本群承诺状态');

  // 提示词注入的「① 说好的事」也按窗口隔离。
  const recall = new RecallRepository(core, undefined, undefined, undefined, recallSettings({}), log, () => at, () => undefined);
  const sources = new Proxy({
    audit: () => ({ available: true, pinned: () => [] }),
    core: () => core,
    recall: () => recall,
    prospective: () => repo,
  }, { get: (target, key) => (key in target ? target[key] : () => undefined) });
  const injection = new Injection({ settings: injectSettings({}), log, sources, now: () => at });
  const render = scope => injection.render({ query: '', at, ...(scope === undefined ? {} : { scope }) }).text;
  const injectDefault = render(undefined);
  assert.ok(!injectDefault.includes(bodyA) && !injectDefault.includes(bodyB), '默认注入不显示群承诺');
  const injectA = render('group:A');
  assert.ok(injectA.includes(bodyA) && !injectA.includes(bodyB), '群 A 注入只显示本群承诺');
  const injectB = render('group:B');
  assert.ok(injectB.includes(bodyB) && !injectB.includes(bodyA), '群 B 注入只显示本群承诺');

  const sentDefault = await repo.remindThen(at, (text) => {
    assert.ok(!text.includes(bodyA) && !text.includes(bodyB), '默认提醒文本不泄露群承诺');
    assert.ok(text.includes(bodyP), '默认提醒仍提私聊承诺');
    return true;
  });
  assert.equal(sentDefault.action, 'reminded');
  const sentA = await repo.remindThen(at, (text) => {
    assert.ok(text.includes(bodyA), '群 A 提醒文本带本群承诺');
    assert.ok(!text.includes(bodyB), '群 A 提醒文本不带乙群承诺');
    return true;
  }, 'group:A');
  assert.equal(sentA.action, 'reminded');

  // 主动话由：桌面默认（无窗口 scope）看不到群承诺/群待办，群窗口只看到本群。
  const deps = { prospective: () => repo, gap: () => undefined, express: () => undefined, log };
  const seedsDefault = collectReasons({ separateDeadlines: false }, at, deps).seeds;
  assert.ok(!seedsDefault.some(seed => seed.text.includes(bodyA) || seed.text.includes(bodyB)), '桌面主动话由默认不含群承诺');
  assert.ok(!seedsDefault.some(seed => seed.text === '甲群报表' || seed.text === '乙群报表'), '桌面主动话由默认不含群待办');
  const seedsA = collectReasons({ separateDeadlines: false, windowScope: 'group:A' }, at, deps).seeds;
  assert.ok(seedsA.some(seed => seed.text.includes(bodyA)), '群 A 主动话由含本群承诺');
  assert.ok(!seedsA.some(seed => seed.text.includes(bodyB)), '群 A 主动话由不含乙群承诺');
  assert.ok(seedsA.some(seed => seed.text === '甲群报表'), '群 A 主动话由含本群待办');
  assert.ok(!seedsA.some(seed => seed.text === '乙群报表'), '群 A 主动话由不含乙群待办');

  assert.equal(repo.completeByText('甲群报表做好了', at), undefined, '默认窗口不能完成群待办');
  assert.equal(repo.todoOf(tA.id, 'group:A')?.done, false);
  const completed = repo.completeByText('甲群报表做好了', at, 'group:A');
  assert.equal(completed?.id, tA.id, '群 A 窗口能完成本群待办');
  assert.equal(repo.todoOf(tA.id, 'group:A')?.done, true);

  // 缺群 id 的群承诺/待办显式拒绝（不落 private，也不落万能 group）。
  assert.throws(() => repo.remember('明天提醒我交群周报', { at: NOW, rawId: rawA.id, scope: 'group', scopeGroup: '   ' }),
    error => error?.code === 'bad-argument');
  assert.throws(() => repo.addTodo('缺群号待办', NOW, { scope: 'group', scopeGroup: '' }),
    error => error?.code === 'bad-argument');

  // 旧库缺 scope 列：ensure 补列后旧行按空 scope（public）降级，默认窗口仍可见。
  const legacyDb = new DatabaseSync(':memory:');
  const legacyStore = new SqliteStore(legacyDb, ':memory:', ':memory:', {}, true);
  t.after(() => legacyStore.close());
  legacyDb.exec(`
    CREATE TABLE memory_promise (
      id TEXT PRIMARY KEY NOT NULL, owner_key TEXT, party TEXT NOT NULL DEFAULT 'user',
      source_raw_id TEXT, settlement_source TEXT, history TEXT NOT NULL DEFAULT '[]',
      fact_id TEXT NOT NULL, text TEXT NOT NULL, due_at INTEGER NOT NULL, remind_at INTEGER NOT NULL,
      grace_until INTEGER NOT NULL, state TEXT NOT NULL, created_at INTEGER NOT NULL,
      settled_at INTEGER NOT NULL, reminded_at INTEGER NOT NULL, time_word TEXT NOT NULL
    );
    CREATE TABLE working_todo (
      id TEXT PRIMARY KEY NOT NULL, owner_key TEXT, text TEXT NOT NULL, created_at INTEGER NOT NULL,
      last_mentioned_at INTEGER NOT NULL, source_raw_id TEXT, expires_at INTEGER NOT NULL, done INTEGER NOT NULL
    );
  `);
  legacyDb.prepare(`INSERT INTO memory_promise
    (id,owner_key,party,source_raw_id,history,fact_id,text,due_at,remind_at,grace_until,state,created_at,settled_at,reminded_at,time_word)
    VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`)
    .run('old-p', '@local', 'user', 'raw-old', '[]', 'old-f', '旧承诺约定', NOW + HOUR, NOW - HOUR, NOW + 2 * HOUR, 'open', NOW - HOUR, 0, 0, '明天');
  legacyDb.prepare(`INSERT INTO working_todo
    (id,owner_key,text,created_at,last_mentioned_at,source_raw_id,expires_at,done)
    VALUES (?,?,?,?,?,?,?,?)`)
    .run('old-t', '@local', '旧待办', NOW, NOW, null, NOW + 3 * DAY, 0);
  const legacyRepo = new ProspectiveRepository(legacyStore, undefined, prospectiveSettings({}), log, () => NOW, () => undefined);
  assert.equal(legacyRepo.ready(), true);
  assert.equal(legacyStore.select('memory_promise', { limit: 5 })[0]?.scope, '', '旧承诺行补列后 scope 为空串');
  assert.ok(legacyRepo.listOpen(NOW + 2 * HOUR).some(item => item.promise.text === '旧承诺约定'), '旧承诺按既有口径降级为 public，默认窗口仍可见');
  assert.ok(legacyRepo.listTodos().some(todo => todo.text === '旧待办'), '旧待办按既有口径降级为 public，默认窗口仍可见');
  const view = legacyDb.prepare('SELECT owner_key, due_at FROM v_promise_deadlines').all();
  assert.equal(view.length, 1, '桌面唤醒视图包含非群旧承诺');
});

test('recall 把窗口 scope 透传给向量/再认分支，群窗口能召回本群事实', t => {
  const seen = [];
  const probeSource = {
    available: true,
    search(text, options) {
      seen.push({ text, options });
      return [];
    },
  };
  probeVector(probeSource, '约定', { enabled: true, limit: 5, scope: 'group:A' });
  probeRecognition(probeSource, '约定', { enabled: true, limit: 5, scope: 'group:A' });
  assert.equal(seen[0].options.scope, 'group:A', 'probeVector 透传窗口 scope');
  assert.equal(seen[1].options.scope, 'group:A', 'probeRecognition 透传窗口 scope');

  const { core, store } = makeCore(t);
  const a = core.addFact({ text: '甲群约定周六爬山', category: 'event', scope: 'group', scopeGroup: 'A', salience: 80 });
  const b = core.addFact({ text: '乙群约定周日看展', category: 'event', scope: 'group', scopeGroup: 'B', salience: 80 });
  const vector = new VectorRepository(core, store, 'literal', 3, false, log);
  vector.sync();
  const recognition = new RecognitionRepository(core, undefined, recognitionSettings({ enable: true }), log, () => NOW);
  const vectorScopes = [];
  const recognitionScopes = [];
  const originalVectorSearch = vector.search.bind(vector);
  const originalRecognitionSearch = recognition.search.bind(recognition);
  vector.search = (text, options) => {
    vectorScopes.push(options?.scope);
    return originalVectorSearch(text, options);
  };
  recognition.search = (text, options) => {
    recognitionScopes.push(options?.scope);
    return originalRecognitionSearch(text, options);
  };
  const recall = new RecallRepository(core, undefined, vector, recognition, recallSettings({}), log, () => NOW, () => undefined);
  const inA = recall.search({ text: '甲群约定周六爬山', scope: 'group:A', at: NOW }).hits;
  assert.ok(inA.some(hit => hit.id === a.id), '群 A 召回命中本群事实');
  assert.ok(!inA.some(hit => hit.id === b.id), '群 A 召回不命中乙群事实');
  assert.equal(vectorScopes.at(-1), 'group:A', 'recall 把 group:A 传给向量分支');
  assert.equal(recognitionScopes.at(-1), 'group:A', 'recall 把 group:A 传给再认分支');
  const plain = recall.search({ text: '甲群约定周六爬山', at: NOW }).hits;
  assert.ok(!plain.some(hit => hit.id === a.id || hit.id === b.id), '默认窗口召回不到群事实');
  assert.equal(vectorScopes.at(-1), undefined, '默认窗口向量分支 scope 为 undefined（默认三档）');
  assert.equal(recognitionScopes.at(-1), undefined, '默认窗口再认分支 scope 为 undefined（默认三档）');
});
