#!/usr/bin/env node
/**
 * 群聊写入侧 scope 门禁（手册 §17 / D-11 写入侧）。
 *
 * 上一轮把读取侧白名单与窗口回看接通了；本门禁钉住写入侧另一半：
 * 1. 会话元数据解析（threadKey / chatType+chatId / groupId / scope / session.metadata）
 *    在 memory-intake、memory-extract、prompt-inject 三处逐项一致，群意图非法 id 能被识别；
 * 2. 真 SQLite 的 memory-core 写入契约：`scope='group'` + `scopeGroup` / `chatId`
 *    正确落 `scope_group`；缺失/空白/冲突群 id 一律落空串（任何窗口不可见），非群不写群号；
 * 3. memory-extract 运行时：群聊 allowGroup 允许时写 `group:<id>`；默认 false 按
 *    `group-chatter` 拒提炼；群 id 缺失/非法按 `group-scope-invalid` 拒绝写入（不落 private）；
 *    非群仍落 private；
 * 4. 源码层接线与反证：intake 把 scope/groupId 放进请求、dedupe 透传 scope、承诺路径继承
 *    scope 且默认群聊不采集；删掉任一处门禁判红。
 *
 * 用法：node tool/check_group_scope_write.mjs
 */
import { readFileSync } from 'node:fs';

const ONDRA = new URL('../plugin-profile/node_modules/@ondra', import.meta.url).pathname.replace(/\/$/, '');
const fail = [];
const ok = [];
function check(condition, passText, failText) {
    if (condition) ok.push(passText);
    else fail.push(failText);
}

const intakeScope = await import(`${ONDRA}/cordis-plugin-ondra-memory-intake/lib/scope.js`);
const extractScope = await import(`${ONDRA}/cordis-plugin-ondra-memory-extract/lib/scope.js`);
const injectScope = await import(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/scope.js`);

// ── 1. 三处 scope 解析逐项对拍 + 群意图非法识别 ─────────────────────────
{
    const cases = [
        { threadKey: 'qq:bot:group:123#456' },
        { threadKey: 'qq:bot:group:123#789' },
        { threadKey: 'qq:bot:private:777' },
        { chatType: 'group', chatId: 'A' },
        { chatType: 'group', chatId: 'A', sender: { id: 'u1' } },
        { session: { metadata: { chatType: 'group', chatId: 'B' } } },
        { agent: { session: { groupId: 'C' } } },
        { scope: 'group:D' },
        { chatId: 'group:E' },
        { chatType: 'private', chatId: 'u1' },
        {},
        { chatType: 'group' },
        { chatType: 'group', chatId: '' },
        { chatType: 'group', chatId: '   ', sender: { id: 'u1' } },
        { scope: 'group:' },
        { groupId: '   ' },
        { chatType: 'private', scope: 'group:A' },
        { chatType: 'group', chatId: 'A', scope: 'group:B' },
    ];
    let sameWindow = true;
    let sameDecision = true;
    for (const context of cases) {
        const a = intakeScope.windowScopeOf(context);
        const b = extractScope.windowScopeOf(context);
        const c = injectScope.windowScopeOf(context);
        if (a !== b || b !== c) {
            sameWindow = false;
            fail.push(`windowScopeOf 不一致 ${JSON.stringify(context)}：intake=${a} extract=${b} inject=${c}`);
        }
        const da = JSON.stringify(intakeScope.scopeDecisionOf(context));
        const db = JSON.stringify(extractScope.scopeDecisionOf(context));
        if (da !== db) {
            sameDecision = false;
            fail.push(`scopeDecisionOf 不一致 ${JSON.stringify(context)}：intake=${da} extract=${db}`);
        }
    }
    check(sameWindow, 'intake / extract / prompt-inject 的窗口 scope 解析逐项一致', '三处窗口 scope 解析出现分叉');
    check(sameDecision, 'intake / extract 的写入 scope 判定逐项一致', '两处写入 scope 判定出现分叉');

    const expect = (context, predicate, label) => check(predicate(intakeScope.scopeDecisionOf(context)), label,
        `${label} —— 实际 ${JSON.stringify(intakeScope.scopeDecisionOf(context))}`);
    expect({ threadKey: 'qq:bot:group:123#456' }, d => d.isGroup && !d.invalid && d.groupId === '123', 'bot-core 群 threadKey → group:123');
    expect({ threadKey: 'qq:bot:group:123#789' }, d => d.isGroup && !d.invalid && d.groupId === '123', '同群不同 sender 得到同一群 id（sender 不参与）');
    expect({ chatType: 'private', chatId: 'u1' }, d => !d.isGroup && d.scope === 'private', '私聊会话判定 private');
    expect({}, d => !d.isGroup && d.scope === undefined, '桌面/未知会话非群（写入默认 private）');
    expect({ scope: 'group', groupId: 'A' }, d => d.isGroup && !d.invalid && d.groupId === 'A', '粗档 scope=group + groupId=A 可写入 group:A');
    expect({ scope: 'group:A' }, d => d.isGroup && !d.invalid && d.groupId === 'A', '窗口 scope=group:A 可写入 group:A');
    expect({ scope: 'group' }, d => d.isGroup && d.invalid, '只有 scope=group 没有群 id → 群意图非法');
    expect({ scope: 'group:' }, d => d.isGroup && d.invalid, '空 group: → 群意图非法');
    expect({ chatType: 'group' }, d => d.isGroup && d.invalid, '只有 chatType=group 没有群 id → 群意图非法');
    expect({ groupId: '   ' }, d => d.isGroup && d.invalid, '空白 groupId → 群意图非法');
    expect({ scope: 'private', groupId: 'A' }, d => d.isGroup && d.invalid, '私聊与群 id 冲突 → 群意图非法（不猜）');
    expect({ chatType: 'group', chatId: 'A', scope: 'group:B' }, d => d.isGroup && d.invalid, '两个群 id 冲突 → 群意图非法');
}

// ── 2. 真 SQLite 写入契约 ────────────────────────────────────────────────
let DatabaseSync;
try {
    ({ DatabaseSync } = await import('node:sqlite'));
}
catch (error) {
    console.error('FAIL 本机 Node 缺少 node:sqlite：' + String(error));
    process.exit(1);
}
const { SqliteStore } = await import(`${ONDRA}/cordis-plugin-ondra-store-sqlite/lib/port.js`);
const { MemoryRepository } = await import(`${ONDRA}/cordis-plugin-ondra-memory-core/lib/repository.js`);
const { completeConfig: memorySettings } = await import(`${ONDRA}/cordis-plugin-ondra-memory-core/lib/settings.js`);
const { MemoryExtractor } = await import(`${ONDRA}/cordis-plugin-ondra-memory-extract/lib/service.js`);
const { completeConfig: extractSettings } = await import(`${ONDRA}/cordis-plugin-ondra-memory-extract/lib/settings.js`);
const { DedupeRepository } = await import(`${ONDRA}/cordis-plugin-ondra-memory-dedupe/lib/service.js`);
const { completeConfig: dedupeSettings } = await import(`${ONDRA}/cordis-plugin-ondra-memory-dedupe/lib/settings.js`);
const { ProspectiveRepository } = await import(`${ONDRA}/cordis-plugin-ondra-memory-prospective/lib/service.js`);
const { completeConfig: prospectiveSettings } = await import(`${ONDRA}/cordis-plugin-ondra-memory-prospective/lib/settings.js`);

const NOW = Date.UTC(2026, 11, 7, 8, 0, 0);
const log = { info() {}, warn() {}, error() {}, debug() {} };
const db = new DatabaseSync(':memory:');
const store = new SqliteStore(db, ':memory:', ':memory:', {}, true);
const core = new MemoryRepository(store, memorySettings({}), log, () => NOW, {});
check(core.ensure().length === 0, '内存真库 ensure 零 issue', '内存真库 ensure 报 issue');
{
    const a = core.addFact({ text: '甲群约定周六爬山', category: 'event', scope: 'group', scopeGroup: 'A' });
    const b = core.addFact({ text: '乙群约定周日看展', category: 'event', scope: 'group', chatId: 'group:B' });
    const priv = core.addFact({ text: '用户在私聊里说怕高', category: 'event' });
    const missing = core.addFact({ text: '缺群号写入', category: 'event', scope: 'group' });
    const blank = core.addFact({ text: '空白群号写入', category: 'event', scope: 'group', scopeGroup: '   ' });
    const conflict = core.addFact({ text: '冲突群号写入', category: 'event', scope: 'group', scopeGroup: 'A', chatId: 'group:B' });
    const nonGroupWithGroup = core.addFact({ text: '私聊带群号', category: 'event', scope: 'private', scopeGroup: 'A' });
    const directWindow = core.addFact({ text: '直接窗口 scope 写入', category: 'event', scope: 'group:D' });

    check(a.scope === 'group' && a.scopeGroup === 'A', '显式 scope=group + scopeGroup=A 落库', `实际 ${a.scope}/${a.scopeGroup}`);
    check(b.scope === 'group' && b.scopeGroup === 'B', 'chatId=group:B 仍兼容落库', `实际 ${b.scope}/${b.scopeGroup}`);
    check(priv.scope === 'private' && priv.scopeGroup === '', '缺省非群落 private 且无群号', `实际 ${priv.scope}/${priv.scopeGroup}`);
    check(missing.scope === 'group' && missing.scopeGroup === '', '缺群号的群写入落不可见空群号（不是万能 key）', `实际 ${missing.scope}/${missing.scopeGroup}`);
    check(blank.scope === 'group' && blank.scopeGroup === '', '空白群号清洗后落空串', `实际 ${blank.scope}/${blank.scopeGroup}`);
    check(conflict.scope === 'group' && conflict.scopeGroup === '', '显式群号与 chatId 冲突落空串（不猜归属）', `实际 ${conflict.scope}/${conflict.scopeGroup}`);
    check(nonGroupWithGroup.scope === 'private' && nonGroupWithGroup.scopeGroup === '', '非群记录不写群号（不串 scope）', `实际 ${nonGroupWithGroup.scope}/${nonGroupWithGroup.scopeGroup}`);
    check(directWindow.scope === 'group' && directWindow.scopeGroup === 'D', '显式 scope=group:D 归一成 group + scopeGroup=D', `实际 ${directWindow.scope}/${directWindow.scopeGroup}`);

    const ids = rows => new Set(rows.map(row => row.id));
    const inA = ids(core.listFacts({ scopes: ['private', 'owner', 'public', 'group:A'] }));
    const inB = ids(core.listFacts({ scopes: ['private', 'owner', 'public', 'group:B'] }));
    const defaults = ids(core.listFacts({ scopes: ['private', 'owner', 'public'] }));
    check(inA.has(a.id) && !inA.has(b.id), '群 A 窗口看得到 A 看不到 B', '群 A 窗口隔离失败');
    check(inB.has(b.id) && !inB.has(a.id), '群 B 窗口看得到 B 看不到 A', '群 B 窗口隔离失败');
    check(!inA.has(missing.id) && !inB.has(missing.id) && !defaults.has(missing.id), '缺群号写入对任何窗口不可见', '缺群号写入漏进窗口');
    check(!defaults.has(a.id) && !defaults.has(b.id), '默认窗口看不到任何群记忆', '默认窗口漏出群记忆');
    check(defaults.has(priv.id), '默认窗口看得到私聊记忆', '默认窗口丢了私聊记忆');
}

// ── 2b. 承诺写入路径也继承 scope，跨群同文不判成重复 ─────────────────────
{
    const prospective = new ProspectiveRepository(store, core, prospectiveSettings({}), log, () => NOW);
    check(prospective.ready() === true, '承诺仓库建表成功', '承诺仓库建表失败');
    const rawA = core.appendTurn({ turnId: 'p-raw-a', role: 'user', text: '明天提醒我交周报', at: NOW });
    const promiseA = prospective.remember('明天提醒我交周报', { at: NOW, rawId: rawA.id, scope: 'group', scopeGroup: 'A' });
    const factA = core.getFact(promiseA.factId);
    check(factA?.scope === 'group' && factA?.scopeGroup === 'A', '承诺事实继承 group:A scope', `实际 ${factA?.scope}/${factA?.scopeGroup}`);
    const rawB = core.appendTurn({ turnId: 'p-raw-b', role: 'user', text: '明天提醒我交周报', at: NOW + 1000 });
    const promiseB = prospective.remember('明天提醒我交周报', { at: NOW + 1000, rawId: rawB.id, scope: 'group', scopeGroup: 'B' });
    const factB = core.getFact(promiseB.factId);
    check(promiseB.id !== promiseA.id && factB?.scope === 'group' && factB?.scopeGroup === 'B',
        '不同群的同文承诺不合并（各自落本群 scope）', `实际 ${promiseB.id === promiseA.id} ${factB?.scope}/${factB?.scopeGroup}`);
}

// ── 3. memory-extract 运行时写入行为 ─────────────────────────────────────
{
    const candidate = (text, quote) => ({
        text, subject: 'user', category: 'event', kind: 'episode',
        evidence: [{ quote, messageIndex: 0, source: 'USER' }],
    });
    function makeExtractor(allowGroup) {
        return new MemoryExtractor({
            core: () => core,
            settings: extractSettings({ allowGroup, maxInputChars: 500 }),
            log, now: () => NOW,
            gateway: () => ({
                available: true,
                async complete(input) {
                    const body = input.messages[0].content;
                    const quote = body.includes('野餐') ? '甲群约定周日野餐'
                        : body.includes('乙群') ? '乙群约定周日看展' : '甲群约定周六爬山';
                    return { text: JSON.stringify({ facts: [candidate(quote, quote)] }) };
                },
            }),
        });
    }
    const allowed = makeExtractor(true);
    const groupA = await allowed.extract({
        turnId: 'g-a', scope: 'group:A',
        messages: [{ role: 'user', text: '甲群约定周六爬山' }],
    });
    check(groupA.ok && groupA.written === 1, 'allowGroup=true 群 A 提炼写入 1 条', JSON.stringify(groupA.rejections));
    const groupRow = core.listFacts({ scopes: ['private', 'owner', 'public', 'group:A'] }).find(row => row.text === '甲群约定周六爬山' && row.scope === 'group' && row.scopeGroup === 'A');
    check(groupRow !== undefined, '群 A 提炼事实落 scope=group + scopeGroup=A', '群 A 事实归属不对');

    const groupB = await allowed.extract({
        turnId: 'g-b', scope: 'group', groupId: 'B',
        messages: [{ role: 'user', text: '乙群约定周日看展' }],
    });
    const rowB = core.listFacts({ scopes: ['private', 'owner', 'public', 'group:B'] }).find(row => row.text === '乙群约定周日看展' && row.scopeGroup === 'B');
    check(groupB.written === 1 && rowB !== undefined, '粗档 scope=group + groupId=B 落 group:B', '粗档群请求归属不对');

    const groupC = await allowed.extract({
        turnId: 'g-c', threadKey: 'qq:bot:group:C#u1',
        messages: [{ role: 'user', text: '甲群约定周六爬山' }],
    });
    const rowC = core.listFacts({ scopes: ['private', 'owner', 'public', 'group:C'] }).find(row => row.scopeGroup === 'C');
    check(groupC.written === 1 && rowC !== undefined, 'threadKey 元数据也能落 group:C', 'threadKey 群写入失败');

    const priv = await allowed.extract({
        turnId: 'p-1', chatType: 'private', chatId: 'u1',
        messages: [{ role: 'user', text: '甲群约定周六爬山' }],
    });
    const privRow = core.listFacts({ scopes: ['private', 'owner', 'public'] }).find(row => row.scope === 'private' && row.text === '甲群约定周六爬山' && !row.scopeGroup);
    check(priv.written === 1 && privRow !== undefined, '非群请求仍落 private 且不写群号', '非群请求串 scope');

    const before = core.countFacts();
    for (const extra of [{ scope: 'group' }, { scope: 'group:' }, { chatType: 'group' }, { scope: 'private', groupId: 'A' }]) {
        const invalid = await allowed.extract({
            turnId: 'bad-' + JSON.stringify(extra),
            messages: [{ role: 'user', text: '甲群约定周六爬山' }],
            ...extra,
        });
        check(invalid.ok === true && invalid.written === 0 && invalid.facts.length === 0 &&
            invalid.rejections.some(item => item.code === 'group-scope-invalid'),
        `非法群请求拒绝写入 ${JSON.stringify(extra)}`, JSON.stringify(invalid.rejections));
    }
    check(core.countFacts() === before, '非法群请求一条都没落库（不落 private 也不落空 group）', '非法群请求写入了事实');

    const denied = makeExtractor(false);
    const rejected = await denied.extract({
        turnId: 'denied', scope: 'group:A',
        messages: [{ role: 'user', text: '甲群约定周六爬山' }],
    });
    check(rejected.ok === true && rejected.written === 0 && rejected.facts.length === 0 &&
        rejected.rejections.some(item => item.code === 'group-chatter'),
    'allowGroup=false 仍按 group-chatter 拒绝提炼', JSON.stringify(rejected.rejections));
    check(core.countFacts() === before, 'allowGroup=false 群聊一条都没落库', 'allowGroup=false 仍写入事实');

    const proposed = await allowed.propose({
        turnId: 'propose', scope: 'group:A',
        messages: [{ role: 'user', text: '甲群约定周日野餐' }],
    });
    check(proposed.facts[0]?.scope === 'group' && proposed.facts[0]?.scopeGroup === 'A',
        'propose 返回的事实带 scope/scopeGroup（判重落库可透传）',
        JSON.stringify(proposed.facts[0]));
    const dedupe = new DedupeRepository(core, dedupeSettings({}), log, () => NOW);
    const settled = dedupe.settle({ ...proposed.facts[0], rawId: undefined, at: NOW });
    check(settled.written === true && settled.record?.scope === 'group' && settled.record?.scopeGroup === 'A',
        'dedupe.settle 落库仍保留 group:A（判重路径不丢 scope）',
        JSON.stringify({ written: settled.written, scope: settled.record?.scope, group: settled.record?.scopeGroup }));
}

// ── 4. 源码层接线与反证 ──────────────────────────────────────────────────
{
    const intakeIndex = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-intake/lib/index.js`, 'utf8');
    const intakePromise = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-intake/lib/promise.js`, 'utf8');
    const extractService = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-extract/lib/service.js`, 'utf8');
    const repository = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-core/lib/repository.js`, 'utf8');
    const dedupeService = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-dedupe/lib/service.js`, 'utf8');
    const dedupeEvolution = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-dedupe/lib/evolution.js`, 'utf8');
    const prospective = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-prospective/lib/service.js`, 'utf8');

    check(intakeIndex.includes("from './scope.js'") && intakeIndex.includes('scopeDecisionOf'),
        'memory-intake 从本地 scope 镜像解析会话元数据', 'intake 未接 scope 解析');
    check(intakeIndex.includes('...batchScope') && intakeIndex.includes('...scopeFieldsOf(scopeInfoOf(session))'),
        'intake 把窗口 scope/群 id 放进请求并保留 session/event 元数据', 'intake 请求未带 scope/groupId');
    check(intakeIndex.includes('scopeKeyOfEntry') && intakeIndex.includes('batchScopeInfo'),
        'intake 按 scope 分区批次（甲群/私聊/乙群不混批）', 'intake 未按 scope 分区批次');
    check(intakeIndex.includes('groupBlocked') && intakeIndex.includes("scopeInfo.isGroup ? {scope:'group', scopeGroup:scopeInfo.groupId} : {}"),
        '群聊默认不采集承诺/待办；允许时承诺继承 group scope', 'intake 承诺路径未处理群 scope');
    check(intakePromise.includes('scope: options.scope') && intakePromise.includes('scopeGroup: options.scopeGroup'),
        'catchPromises 把 scope/scopeGroup 传给 remember', 'promise 采集未透传 scope');
    check(prospective.includes('scope: options.scope') && prospective.includes('scopeGroup: options.scopeGroup'),
        'prospective.remember 把 scope/scopeGroup 传给 addFact', '承诺写记忆未透传 scope');
    check(prospective.includes('scopeOptions.scopeGroup') && prospective.includes('findSamePromise(body, at, options?.sourceId, party, rawId, options)'),
        'prospective 判重按 scope 区分（不把群承诺当私聊重复）', '承诺判重未区分 scope');

    check(extractService.includes("from './scope.js'") && extractService.includes('scopeDecisionOf'),
        'memory-extract 解析请求 scope', 'extract 未接 scope 解析');
    check(extractService.includes("scopeInfo.isGroup && !this.settings.allowGroup"),
        'extract 群聊准入红线按 isGroup 判定（覆盖 group:<id> 与元数据）', 'extract 群聊门仍只认 scope==="group"');
    check(extractService.includes('group-scope-invalid'),
        'extract 对缺/坏群 id 显式拒绝（group-scope-invalid）', 'extract 未处理非法群 id');
    const hasExtractScopeWire = source => {
        const calls = source.match(/core\.addFact\(\{/g) ?? [];
        const start = source.indexOf('core.addFact({');
        const block = start < 0 ? '' : source.slice(start, source.indexOf('});', start) + 3);
        return calls.length === 1 && block.includes('...scopeFields');
    };
    check(hasExtractScopeWire(extractService),
        'extract 的 addFact 调用透传 scopeFields（scope + scopeGroup）', 'extract addFact 未透传 scope');
    check(!hasExtractScopeWire(extractService.replaceAll('...scopeFields,', '')),
        '反证：删掉 addFact 里的 scopeFields 透传，接线断言会判红', '接线断言对缺失 scopeFields 不敏感');
    check(!extractService.includes("if ((request.scope ?? 'private') === 'group' && !this.settings.allowGroup)"),
        '反证：旧的只认 scope==="group" 的准入写法已替换', '旧的 scope==="group" 写法仍在');

    check(repository.includes('item?.scopeGroup') && repository.includes("scope === 'group' ? scopeGroupOf(input) : ''"),
        'memory-core 接受显式 scopeGroup，且非群不写群号', 'memory-core 未接受 scopeGroup 或仍无条件写群号');
    check(dedupeService.includes('scope: request.scope') && dedupeService.includes('scopeGroup: request.scopeGroup'),
        'memory-dedupe write 透传 scope/scopeGroup', 'dedupe write 未透传 scope');
    check(dedupeEvolution.includes('scopeKeyOf(left) === scopeKeyOf(right)') &&
        dedupeEvolution.includes("return 'group:' + String(item?.scopeGroup ?? '')"),
    'dedupe sameKind 按 scope + scopeGroup 精确区分群', 'dedupe sameKind 未区分群 id');
}

if (fail.length > 0) {
    console.error(`FAIL 群聊写入侧 scope 门禁：${fail.length} 项不合规 / ${ok.length} 项通过`);
    for (const line of fail) console.error(`  - ${line}`);
    process.exit(1);
}
console.log(`OK 群聊写入侧 scope 门禁通过（${ok.length} 项断言：解析对拍 / 真库写入 / 提炼运行时 / 接线反证）`);
process.exit(0);
