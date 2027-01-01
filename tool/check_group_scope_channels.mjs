#!/usr/bin/env node
/**
 * 群窗口通道一致性门禁（手册 §17 / D-11 第二十轮）。
 *
 * 为什么单独一道：`check_group_scope_isolation` 测 memory-recall 的 scope 模型与
 * `loadCorpus` 查询，`check_group_scope_wiring` 测 prompt-inject 的镜像与渲染，
 * `check_group_scope_write` 测写入侧落库。但向量 / recognition / humanlike 固定回忆
 * 与承诺/待办提醒路径仍可能各写一套过滤：它们此前一刀切 `scope === 'group'` 跳过，
 * 或表里根本没有 scope 列——群窗口里这些通道永远看不到本群事实，群承诺/待办还可能
 * 跨窗口被主动提醒。
 *
 * 本门禁钉住五件事：
 * 1. 新增的 scope 镜像（vector / recognition / humanlike / prospective）与
 *    memory-recall 的 `scope-model.js` 逐项一致（白名单 / record 可见性 / 缓存键 / 空 id）；
 * 2. 向量索引同步不再排除群、查询按窗口 scope 过滤，持久化行带 scope 列；
 * 3. recognition 索引按窗口 scope 分键重建、查询条件带 scopes、旧数据保守降级；
 * 4. humanlike 固定回忆 / 勾起 / 联想按窗口 scope 过滤；
 * 5. 承诺/待办表带 scope 列、提醒/待办读取按窗口隔离，桌面默认与唤醒视图不含群约定；
 * 6. 源码层接线与反证（恢复旧的一刀切或漏传 scope 会判红）。
 *
 * 用法：node tool/check_group_scope_channels.mjs
 */
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';

const ONDRA = new URL('../plugin-profile/node_modules/@ondra', import.meta.url).pathname.replace(/\/$/, '');
const fail = [];
const ok = [];
function check(condition, passText, failText) {
    if (condition) ok.push(passText);
    else fail.push(failText);
}

const NOW = Date.UTC(2026, 11, 7, 8, 0, 0);
const HOUR = 3_600_000;
const DAY = 86_400_000;
const log = { info() {}, warn() {}, error() {}, debug() {} };
const vectorLog = () => {};

// ── 1. scope 镜像逐项对拍 ─────────────────────────────────────────────
{
    const recallScope = await import(`${ONDRA}/cordis-plugin-ondra-memory-recall/lib/scope-model.js`);
    const mirrors = {
        'prompt-inject': await import(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/scope.js`),
        'memory-intake': await import(`${ONDRA}/cordis-plugin-ondra-memory-intake/lib/scope.js`),
        'memory-extract': await import(`${ONDRA}/cordis-plugin-ondra-memory-extract/lib/scope.js`),
        'memory-vector': await import(`${ONDRA}/cordis-plugin-ondra-memory-vector/lib/scope.js`),
        'memory-recognition': await import(`${ONDRA}/cordis-plugin-ondra-memory-recognition/lib/scope.js`),
        'memory-humanlike': await import(`${ONDRA}/cordis-plugin-ondra-memory-humanlike/lib/scope.js`),
        'memory-prospective': await import(`${ONDRA}/cordis-plugin-ondra-memory-prospective/lib/scope.js`),
    };
    const windows = [undefined, 'private', 'owner', 'public', 'group:A', 'group:B', 'group:', '  group:A  ', 'group:A B', 'bogus'];
    const records = ['private', 'owner', 'public', '', 'group', 'group:', 'group:A', 'group:B', '  group:A  ', 'unknown'];
    const recordCases = [
        { scope: 'group', scopeGroup: 'A' }, { scope: 'group', scopeGroup: 'B' },
        { scope: 'group', scopeGroup: '' }, { scope: 'group:A' }, { scope: 'group:' },
        { scope: 'private' }, { scope: 'public' }, { scope: '' }, {},
    ];
    for (const [name, mirror] of Object.entries(mirrors)) {
        let same = true;
        for (const window of windows) {
            if (JSON.stringify(recallScope.visibleScopes(window)) !== JSON.stringify(mirror.visibleScopes(window))) {
                same = false;
                fail.push(`${name} visibleScopes(${JSON.stringify(window)}) 与 recall 不一致`);
            }
            if (recallScope.corpusKeyOf(window) !== mirror.corpusKeyOf(window)) {
                same = false;
                fail.push(`${name} corpusKeyOf(${JSON.stringify(window)}) 与 recall 不一致`);
            }
            for (const record of records) {
                if (recallScope.scopeVisible(record, window) !== mirror.scopeVisible(record, window)) {
                    same = false;
                    fail.push(`${name} scopeVisible(${JSON.stringify(record)}, ${JSON.stringify(window)}) 不一致`);
                }
            }
            for (const record of recordCases) {
                if (recallScope.recordVisible(record, window) !== mirror.recordVisible(record, window)) {
                    same = false;
                    fail.push(`${name} recordVisible(${JSON.stringify(record)}, ${JSON.stringify(window)}) 不一致`);
                }
            }
        }
        for (const record of recordCases) {
            if (recallScope.recordScopeOf(record) !== mirror.recordScopeOf(record)) {
                same = false;
                fail.push(`${name} recordScopeOf(${JSON.stringify(record)}) 不一致`);
            }
        }
        check(same, `${name} 的 scope 镜像与 recall scope-model 逐项一致`, `${name} 的 scope 镜像与 recall 出现分叉`);
    }
}

// ── 2. 真库运行时：向量 / recognition / humanlike / 承诺待办 ──────────
const { SqliteStore } = await import(`${ONDRA}/cordis-plugin-ondra-store-sqlite/lib/port.js`);
const { MemoryRepository } = await import(`${ONDRA}/cordis-plugin-ondra-memory-core/lib/repository.js`);
const { completeConfig: memorySettings } = await import(`${ONDRA}/cordis-plugin-ondra-memory-core/lib/settings.js`);
const { VectorRepository } = await import(`${ONDRA}/cordis-plugin-ondra-memory-vector/lib/service.js`);
const { RecognitionRepository } = await import(`${ONDRA}/cordis-plugin-ondra-memory-recognition/lib/service.js`);
const { completeConfig: recognitionSettings } = await import(`${ONDRA}/cordis-plugin-ondra-memory-recognition/lib/settings.js`);
const { HumanlikeRepository } = await import(`${ONDRA}/cordis-plugin-ondra-memory-humanlike/lib/service.js`);
const { completeConfig: humanlikeSettings } = await import(`${ONDRA}/cordis-plugin-ondra-memory-humanlike/lib/settings.js`);
const { ProspectiveRepository } = await import(`${ONDRA}/cordis-plugin-ondra-memory-prospective/lib/service.js`);
const { completeConfig: prospectiveSettings } = await import(`${ONDRA}/cordis-plugin-ondra-memory-prospective/lib/settings.js`);

const db = new DatabaseSync(':memory:');
const store = new SqliteStore(db, ':memory:', ':memory:', {}, true);
const core = new MemoryRepository(store, memorySettings({}), log, () => NOW, {});
check(core.ensure().length === 0, '真库 ensure 零 issue', '真库 ensure 报 issue');
const a = core.addFact({ text: '甲群约定周六爬山', category: 'person', scope: 'group', scopeGroup: 'A', salience: 80, at: NOW - 5 * DAY });
const b = core.addFact({ text: '乙群约定周日看展', category: 'person', scope: 'group', scopeGroup: 'B', salience: 80, at: NOW - 5 * DAY });
const priv = core.addFact({ text: '用户在私聊里约定周末看电影', category: 'person', scope: 'private', salience: 80, at: NOW - 5 * DAY });
const missing = core.addFact({ text: '缺群号旧群约定', category: 'event', scope: 'group', salience: 80, at: NOW - 5 * DAY });

// 2a. 向量：同步包含群记录、查询按窗口过滤、持久化键带 scope。
{
    const vector = new VectorRepository(core, store, 'literal', 3, true, vectorLog);
    const sync = vector.sync();
    check(sync.total === 3, '向量同步包含群 A / 群 B / 私聊（缺群号旧群不进索引）', `实际 ${sync.total}`);
    const ids = hits => new Set(hits.map(hit => hit.id));
    const plain = ids(vector.search('约定', { limit: 20 }));
    const inA = ids(vector.search('约定', { limit: 20, scope: 'group:A' }));
    const inB = ids(vector.search('约定', { limit: 20, scope: 'group:B' }));
    check(plain.has(priv.id) && !plain.has(a.id) && !plain.has(b.id), '向量默认窗口只含默认三档', JSON.stringify([...plain]));
    check(inA.has(a.id) && inA.has(priv.id) && !inA.has(b.id) && !inA.has(missing.id), '向量群 A 窗口含本群 + 默认三档，不含乙群/缺群号', JSON.stringify([...inA]));
    check(inB.has(b.id) && inB.has(priv.id) && !inB.has(a.id), '向量群 B 窗口含本群 + 默认三档，不含甲群', JSON.stringify([...inB]));
    const row = store.select('vector_doc', { where: [{ column: 'id', op: 'eq', value: a.id }], limit: 1 })[0];
    check(row?.scope === 'group' && row?.scope_group === 'A', '向量持久化行真的带 scope / scope_group', JSON.stringify(row && { scope: row.scope, scope_group: row.scope_group }));
    const reloaded = new VectorRepository(core, store, 'literal', 3, true, vectorLog);
    const reloadA = ids(reloaded.search('爬山', { limit: 20, scope: 'group:A' }));
    const reloadPlain = ids(reloaded.search('爬山', { limit: 20 }));
    check(reloadA.has(a.id) && !reloadPlain.has(a.id), '向量重启后持久化索引仍按窗口隔离', JSON.stringify({ reloadA: [...reloadA], reloadPlain: [...reloadPlain] }));
}

// 2b. recognition：查询条件带 scopes、按窗口分键建索引、旧数据/缺群号降级。
{
    const queries = [];
    const records = [
        { id: 'ga', text: '甲群约定爬山', category: 'event', createdAt: 1, salience: 80, scope: 'group', scopeGroup: 'A' },
        { id: 'gb', text: '乙群约定看展', category: 'event', createdAt: 2, salience: 80, scope: 'group', scopeGroup: 'B' },
        { id: 'old', text: '旧数据约定', category: 'event', createdAt: 3, salience: 80, scope: '' },
        { id: 'legacy', text: '缺群号旧群', category: 'event', createdAt: 4, salience: 80, scope: 'group', scopeGroup: '' },
        { id: 'pr', text: '私聊约定', category: 'event', createdAt: 5, salience: 80, scope: 'private' },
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
    const rec = new RecognitionRepository(fakeCore, undefined, recognitionSettings({ enable: true }), log, () => NOW);
    const blockPlain = rec.indexBlock().text;
    const blockA = rec.indexBlock({ scope: 'group:A' }).text;
    const blockB = rec.indexBlock({ scope: 'group:B' }).text;
    check(queries.some(query => query.scopes?.includes('group:A') && !query.scopes.includes('group:B')), 'recognition 的 listFacts 查询条件带窗口 scopes', JSON.stringify(queries.at(-1)));
    check(blockPlain.includes('私聊约定') && !blockPlain.includes('甲群约定爬山') && !blockPlain.includes('乙群约定看展'), 'recognition 默认索引块不含群记录', JSON.stringify(blockPlain));
    check(blockA.includes('甲群约定爬山') && blockA.includes('私聊约定') && blockA.includes('旧数据约定') && !blockA.includes('乙群约定看展') && !blockA.includes('缺群号旧群'), 'recognition 群 A 索引块含本群 + 默认三档 + 旧数据降级，不含乙群/缺群号', JSON.stringify(blockA));
    check(blockB.includes('乙群约定看展') && !blockB.includes('甲群约定爬山'), 'recognition 群 B 索引块只看本群', JSON.stringify(blockB));
    check(rec.indexState('group:A').key === 'group:A' && rec.indexState('group:B').key === 'group:B' && rec.stateOf(undefined).key === 'default', 'recognition 索引缓存键按窗口 scope 分开', JSON.stringify({ a: rec.indexState('group:A').key, b: rec.indexState('group:B').key }));
    const hitA = rec.search('爬山', { scope: 'group:A' }).map(hit => hit.id);
    const hitB = rec.search('爬山', { scope: 'group:B' }).map(hit => hit.id);
    const hitPlain = rec.search('爬山').map(hit => hit.id);
    check(hitA.includes('ga') && !hitA.includes('gb'), 'recognition 群 A 同步识别命中本群不命中乙群', JSON.stringify(hitA));
    check(!hitB.includes('ga') && hitPlain.length === 0, 'recognition 跨群与默认窗口识别不出群事实', JSON.stringify({ hitB, hitPlain }));
    check(rec.search('旧数据', { scope: 'group:B' }).some(hit => hit.id === 'old'), 'recognition 缺 scope 旧数据按 public 降级仍可见', '旧数据在群窗口消失');
    check(!rec.search('缺群号').some(hit => hit.id === 'legacy'), 'recognition 缺群号旧群任何窗口都认不出', '缺群号旧群漏出');
}

// 2c. humanlike：固定回忆 / 勾起 / 联想按窗口 scope 过滤。
{
    const trace = { persisted: false, bump() { return { missCount: 0 }; }, read() { return undefined; } };
    const settings = humanlikeSettings({ longTermBaseHours: 1, minStrength: 0.01, maxStrength: 1 });
    const human = new HumanlikeRepository(core, undefined, settings, trace, log, () => NOW);
    const plain = human.dice({ at: NOW, random: () => 0 });
    const diceA = human.dice({ at: NOW + 4 * DAY, scope: 'group:A', random: () => 0 });
    const diceB = human.dice({ at: NOW + 8 * DAY, scope: 'group:B', random: () => 0 });
    check(plain.candidates === 1 && plain.picked?.id === priv.id, 'humanlike 固定回忆默认窗口只含默认三档', JSON.stringify(plain.picked));
    check(diceA.candidates === 2 && [a.id, priv.id].includes(diceA.picked?.id), 'humanlike 固定回忆群 A 池含本群 + 默认三档', JSON.stringify({ count: diceA.candidates, picked: diceA.picked?.id }));
    check(diceB.candidates === 2 && [b.id, priv.id].includes(diceB.picked?.id), 'humanlike 固定回忆群 B 池不含甲群', JSON.stringify({ count: diceB.candidates, picked: diceB.picked?.id }));
    const candidates = [{ id: a.id, text: a.text }, { id: b.id, text: b.text }, { id: priv.id, text: priv.text }];
    const cueA = human.cue({ text: '爬山', candidates, at: NOW, scope: 'group:A', random: () => 0 });
    const cuePlain = human.cue({ text: '爬山', candidates, at: NOW, random: () => 0 });
    check(cueA.best?.id === a.id && cuePlain.best === null, 'humanlike 勾起按窗口 scope 过滤候选', JSON.stringify({ cueA: cueA.best?.id, cuePlain: cuePlain.best }));
    const edges = {
        [a.id]: [{ id: b.id, via: a.id, relation: 'same_topic', weight: 0.9, score: 0.9 }, { id: priv.id, via: a.id, relation: 'same_topic', weight: 0.8, score: 0.8 }],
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
    const ripplePlain = rippler.ripple(a.id, { at: NOW, maxRings: 1, sameTopicOnly: true });
    const rippleB = rippler.ripple(a.id, { at: NOW, scope: 'group:B', maxRings: 1, sameTopicOnly: true });
    check(rippleA.items.some(item => item.id === priv.id) && !rippleA.items.some(item => item.id === b.id), 'humanlike 联想群 A 可达默认三档、不可达乙群', JSON.stringify(rippleA.items.map(item => item.id)));
    check(ripplePlain.items.length === 0 && rippleB.items.length === 0, 'humanlike 联想非本群/默认窗口不能以群记忆为种子', JSON.stringify({ plain: ripplePlain.items.length, b: rippleB.items.length }));
}

// 2d. 承诺 / 待办：表带 scope 列，提醒/读取按窗口隔离，桌面唤醒视图不含群约定。
{
    const repo = new ProspectiveRepository(store, core, prospectiveSettings({}), log, () => NOW, () => undefined);
    check(repo.ready() === true, '承诺与待办建表成功', '承诺与待办建表失败');
    const bodyA = '明天提醒我交甲群周报', bodyB = '明天提醒我交乙群周报', bodyP = '明天提醒我交私聊周报';
    const rawA = core.appendTurn({ turnId: 'ga', role: 'user', text: bodyA, at: NOW });
    const rawB = core.appendTurn({ turnId: 'gb', role: 'user', text: bodyB, at: NOW });
    const rawP = core.appendTurn({ turnId: 'gp', role: 'user', text: bodyP, at: NOW });
    const dueAt = NOW + HOUR;
    const pA = repo.remember(bodyA, { at: NOW, rawId: rawA.id, scope: 'group', scopeGroup: 'A', dueAt });
    const pB = repo.remember(bodyB, { at: NOW, rawId: rawB.id, scope: 'group', scopeGroup: 'B', dueAt });
    const pP = repo.remember(bodyP, { at: NOW, rawId: rawP.id, dueAt });
    const tA = repo.addTodo('甲群报表', NOW, { scope: 'group', scopeGroup: 'A' });
    repo.addTodo('乙群报表', NOW, { scope: 'group', scopeGroup: 'B' });
    repo.addTodo('私聊报表', NOW, {});
    const at = NOW + 2 * HOUR;
    const promiseRowA = store.select('memory_promise', { where: [{ column: 'id', op: 'eq', value: pA.id }], limit: 1 })[0];
    const todoRowA = store.select('working_todo', { where: [{ column: 'id', op: 'eq', value: tA.id }], limit: 1 })[0];
    check(promiseRowA?.scope === 'group' && promiseRowA?.scope_group === 'A', '承诺表真的落 scope / scope_group', JSON.stringify(promiseRowA && { scope: promiseRowA.scope, group: promiseRowA.scope_group }));
    check(todoRowA?.scope === 'group' && todoRowA?.scope_group === 'A', '待办表真的落 scope / scope_group', JSON.stringify(todoRowA && { scope: todoRowA.scope, group: todoRowA.scope_group }));
    const texts = items => new Set(items.map(item => item.promise?.text ?? item.text));
    const openPlain = texts(repo.listOpen(at));
    const openA = texts(repo.listOpen(at, 'group:A'));
    const openB = texts(repo.listOpen(at, 'group:B'));
    check(openPlain.has(bodyP) && !openPlain.has(bodyA) && !openPlain.has(bodyB), '承诺 listOpen 默认窗口不含群承诺', JSON.stringify([...openPlain]));
    check(openA.has(bodyA) && openA.has(bodyP) && !openA.has(bodyB), '承诺 listOpen 群 A 只含本群 + 默认三档', JSON.stringify([...openA]));
    check(openB.has(bodyB) && !openB.has(bodyA), '承诺 listOpen 群 B 看不到甲群', JSON.stringify([...openB]));
    const duePlain = texts(repo.dueForReminder(at));
    const dueA = texts(repo.dueForReminder(at, 'group:A'));
    const dueB = texts(repo.dueForReminder(at, 'group:B'));
    check(duePlain.has(bodyP) && !duePlain.has(bodyA) && !duePlain.has(bodyB), '到期提醒默认窗口不含群承诺', JSON.stringify([...duePlain]));
    check(dueA.has(bodyA) && !dueA.has(bodyB), '到期提醒群 A 含本群不含乙群', JSON.stringify([...dueA]));
    check(dueB.has(bodyB) && !dueB.has(bodyA), '到期提醒群 B 含本群不含甲群', JSON.stringify([...dueB]));
    const todoPlain = texts(repo.listTodos());
    const todoA = texts(repo.listTodos('group:A'));
    const todoB = texts(repo.listTodos('group:B'));
    check(todoPlain.has('私聊报表') && !todoPlain.has('甲群报表') && !todoPlain.has('乙群报表'), '待办默认窗口不含群待办', JSON.stringify([...todoPlain]));
    check(todoA.has('甲群报表') && !todoA.has('乙群报表'), '待办群 A 只含本群 + 私聊', JSON.stringify([...todoA]));
    check(todoB.has('乙群报表') && !todoB.has('甲群报表'), '待办群 B 只含本群 + 私聊', JSON.stringify([...todoB]));
    check(repo.promiseOf(pA.id) === undefined && repo.promiseOf(pA.id, 'group:A')?.text === bodyA && repo.promiseOf(pA.id, 'group:B') === undefined, '承诺按 id 读取也按窗口隔离', '承诺按 id 跨窗口泄漏');
    check(repo.todoOf(tA.id) === undefined && repo.todoOf(tA.id, 'group:A')?.text === '甲群报表', '待办按 id 读取也按窗口隔离', '待办按 id 跨窗口泄漏');
    const view = db.prepare('SELECT owner_key, due_at FROM v_promise_deadlines').all();
    check(view.length === 1, '桌面唤醒视图只含非群约定（群承诺不触发桌面唤醒）', JSON.stringify(view));
    void pP; void pB;
}

// ── 3. 源码层接线与反证 ───────────────────────────────────────────────
{
    const recallService = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-recall/lib/service.js`, 'utf8');
    const recallExternal = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-recall/lib/external.js`, 'utf8');
    const vectorService = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-vector/lib/service.js`, 'utf8');
    const recognitionService = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-recognition/lib/service.js`, 'utf8');
    const humanlikeService = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-humanlike/lib/service.js`, 'utf8');
    const prospectiveService = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-prospective/lib/service.js`, 'utf8');
    const prospectiveSchema = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-prospective/lib/schema.js`, 'utf8');
    const prospectiveStore = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-prospective/lib/store.js`, 'utf8');
    const prospectiveReview = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-prospective/lib/review.js`, 'utf8');
    const intakeIndex = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-intake/lib/index.js`, 'utf8');
    const intakePromise = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-intake/lib/promise.js`, 'utf8');
    const injectBlocks = readFileSync(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/blocks.js`, 'utf8');
    const proactiveCollect = readFileSync(`${ONDRA}/cordis-plugin-ondra-proactive-reason/lib/collect.js`, 'utf8');

    check(recallService.includes('scope: windowScope') && recallService.match(/scope:\s*windowScope/g)?.length >= 2,
        'recall 把窗口 scope 传给向量与再认探测', 'recall 未把 scope 传给外部通道');
    check(recallExternal.includes('scope: options.scope'), 'external 探测把 scope 透传给 source.search', 'external 探测漏传 scope');
    check(!recallExternal.includes('source.search(text, { limit: options.limit })'), '反证：旧的只传 limit 的探测写法已消失', '旧的只传 limit 探测写法仍在');

    check(!vectorService.includes("record.scope === 'group'"), '反证：向量同步不再一刀切跳过 group', '向量同步仍保留 record.scope === group 跳过');
    check(vectorService.includes('recordVisible') && vectorService.includes('visibleDoc('), '向量查询按 scope 白名单过滤（visibleDoc / recordVisible）', '向量查询未按 scope 过滤');
    check(vectorService.includes("name: 'scope_group'") && vectorService.includes('scope_group: doc.scopeGroup'), '向量持久化表与写入带 scope/scope_group', '向量持久化未带 scope 列');

    check(!recognitionService.includes("record.scope === 'group'"), '反证：recognition 扫描不再一刀切跳过 group', 'recognition 扫描仍保留 record.scope === group 跳过');
    check(recognitionService.includes('scopes: [...visibleScopes(windowScope)]') && recognitionService.includes('recordVisible(record, windowScope)'),
        'recognition collect 把 visibleScopes 放进查询条件并复核 recordVisible', 'recognition collect 未按窗口 scope 查询');
    check(recognitionService.includes('corpusKeyOf(windowScope)') && recognitionService.includes('this.states'), 'recognition 索引缓存按窗口 scope 分键', 'recognition 索引未按窗口 scope 分键');

    check(!humanlikeService.includes("record.scope !== 'group'") && !humanlikeService.includes("record.scope === 'group'"),
        '反证：humanlike 不再一刀切排除 group', 'humanlike 仍保留 record.scope === group 过滤');
    check(humanlikeService.includes('recordVisible(record, windowScope)') && humanlikeService.includes('visibleScopes(options.scope)'),
        'humanlike 固定回忆/勾起/联想按窗口 scope 过滤', 'humanlike 未按窗口 scope 过滤');

    check(prospectiveSchema.includes("name: 'scope_group'") && prospectiveSchema.includes("name: 'scope'"), '承诺/待办表声明 scope 与 scope_group 列', '承诺/待办表缺 scope 列');
    check(prospectiveStore.includes("(scope IS NULL OR scope <> 'group')") && prospectiveStore.includes('DROP VIEW IF EXISTS v_promise_deadlines'),
        '桌面唤醒视图排除群承诺且旧库会重建视图', '桌面唤醒视图仍含群承诺或未重建');
    check(prospectiveService.includes('recordVisible') && prospectiveService.includes('visibleIn(record, windowScope)') &&
        prospectiveService.includes('dueForReminder(at, windowScope)') && prospectiveService.includes('listTodos(windowScope)'),
        '承诺/待办读取按窗口 scope 过滤', '承诺/待办读取未按窗口 scope 过滤');
    check(prospectiveReview.includes('samePromiseScope') && prospectiveReview.includes('repo.promiseOf(id, windowScope)'),
        '承诺复核按同 scope 核验并按窗口查承诺', '承诺复核未按 scope 核验');
    check(intakeIndex.includes('batchWindowScope') && intakeIndex.includes('windowScopeOfInfo(scopeInfo)'),
        'intake 把窗口 scope 传给承诺复核与提醒偏好路径', 'intake 未透传窗口 scope');
    check(intakePromise.includes('listTodos(windowScope)') && intakePromise.includes('dueForReminder(at, windowScope)') &&
        intakePromise.includes('completeByText?.(line.text, at, windowScope)'),
        'catchPromises 的查重/完成路径按窗口 scope 隔离', 'catchPromises 未按窗口 scope 隔离');
    check(injectBlocks.includes('service.dueForReminder(at, windowScope)') &&
        injectBlocks.includes('plans?.statusForFact?.(record.id, at, windowScope)') &&
        injectBlocks.includes('scope: windowScope'),
        'prompt-inject 把窗口 scope 传给承诺/待办与 humanlike 联想', 'prompt-inject 漏传窗口 scope');
    check(proactiveCollect.includes('dueForReminder(at, input.windowScope)') && proactiveCollect.includes('listTodos(input.windowScope)'),
        'proactive-reason 收集承诺/待办时透传窗口 scope（桌面默认不含群）', 'proactive-reason 未透传窗口 scope');

    // 负向探针：旧写法必须消失。
    check(!prospectiveService.includes('storeSelectPromises({where:[{column:\'fact_id\',op:\'eq\',value:factId}],limit:1});'),
        '反证：statusForFact 旧的无窗口查询已消失', 'statusForFact 仍是旧的无窗口查询');
    check(!injectBlocks.includes('const list = service.dueForReminder(at).filter(item => !item.promise.remindedAt);'),
        '反证：prompt-inject 旧的 dueForReminder(at) 调用已消失', 'prompt-inject 仍保留 dueForReminder(at)');
    check(!injectBlocks.includes('humanlike.ripple(seed, { at, maxRings: settings.rippleRings, sameTopicOnly:true })'),
        '反证：prompt-inject 旧的 ripple 调用未传 scope 已消失', 'prompt-inject 仍保留未传 scope 的 ripple 调用');
}

if (fail.length > 0) {
    console.error(`FAIL 群窗口通道一致性门禁：${fail.length} 项不合规 / ${ok.length} 项通过`);
    for (const line of fail) console.error(`  - ${line}`);
    process.exit(1);
}
console.log(`OK 群窗口通道一致性门禁通过（${ok.length} 项断言：镜像对拍 / 向量与再认分键过滤 / humanlike 三路 / 承诺待办隔离 / 接线反证）`);
process.exit(0);
