#!/usr/bin/env node
/**
 * 群聊回看与成员权限接线门禁（手册 §17 / D-11）。
 *
 * 为什么单独一道：`check_group_scope_isolation` 测的是 memory-recall 的 scope 模型与
 * `loadCorpus` 查询；`check_group_scope_sql` 测真 SQLite 的 `scope_group` 列。两者都绿
 * 仍可能出现「窗口算对了、查询带上了、但 prompt-inject 没把窗口 scope 传下去，或
 * 渲染前又把 group 整档一刀切掉」——症状是群里她什么都想不起来，或甲群漏进乙群。
 *
 * 本门禁钉住四件事：
 * 1. prompt-inject 的 scope 镜像与 memory-recall 的 `scope-model.js` 逐项一致（白名单、
 *    record 可见性、缓存键、空 id 退化），不许两边各写一套慢慢漂移；
 * 2. 宿主 session 元数据（bot-core threadKey / chatType+chatId / groupId / scope）
 *    能解析成窗口 scope；sender 不参与权限，空/坏群 id 与冲突元数据退回默认三档；
 * 3. `Injection.render()` 按 scope 白名单过滤（本群 + 默认三档），隐藏条数有计数与降级说明；
 * 4. 源码层接线：prompt-inject 把 scope 传给 recall.search 与去重服务，memory-recall 的
 *    loadCorpus/ensureIndex 按 windowScope 走；含负向探针（旧的一刀切 `row.scope === 'group'`
 *    与硬编码三档都会判红）。
 *
 * 用法：node tool/check_group_scope_wiring.mjs
 */
import { readFileSync } from 'node:fs';

const ONDRA = new URL('../plugin-profile/node_modules/@ondra', import.meta.url).pathname.replace(/\/$/, '');
const fail = [];
const ok = [];
function check(condition, passText, failText) {
    if (condition) ok.push(passText);
    else fail.push(failText);
}

const recallScope = await import(`${ONDRA}/cordis-plugin-ondra-memory-recall/lib/scope-model.js`);
const injectScope = await import(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/scope.js`);
const { Injection } = await import(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/service.js`);
const { completeConfig: injectConfig } = await import(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/settings.js`);
const { threadKeyOf } = await import(`${ONDRA}/cordis-plugin-ondra-bot-core/lib/event.js`);

// ── 1. 两侧 scope 口径逐项对拍（结构对位，不 import 邻居源码） ─────────
{
    const windows = [undefined, 'private', 'owner', 'public', 'group:A', 'group:B', 'group:', '  group:A  ', 'group:A B', 'bogus'];
    const records = [
        'private', 'owner', 'public', '', 'group', 'group:', 'group:A', 'group:B', '  group:A  ', 'unknown',
    ];
    let sameVisible = true;
    for (const window of windows) {
        if (JSON.stringify(recallScope.visibleScopes(window)) !== JSON.stringify(injectScope.visibleScopes(window))) {
            sameVisible = false;
            fail.push(`visibleScopes(${JSON.stringify(window)}) 两侧不一致：recall=${JSON.stringify(recallScope.visibleScopes(window))} inject=${JSON.stringify(injectScope.visibleScopes(window))}`);
        }
        if (recallScope.corpusKeyOf(window) !== injectScope.corpusKeyOf(window)) {
            sameVisible = false;
            fail.push(`corpusKeyOf(${JSON.stringify(window)}) 两侧不一致`);
        }
        for (const record of records) {
            if (recallScope.scopeVisible(record, window) !== injectScope.scopeVisible(record, window)) {
                sameVisible = false;
                fail.push(`scopeVisible(${JSON.stringify(record)}, ${JSON.stringify(window)}) 两侧不一致`);
            }
        }
    }
    check(sameVisible, 'prompt-inject 的 scope 镜像与 memory-recall 的 scope-model 逐项一致', '两侧 scope 口径出现分叉');

    const recordCases = [
        { scope: 'group', scopeGroup: 'A' },
        { scope: 'group', scopeGroup: 'B' },
        { scope: 'group', scopeGroup: '' },
        { scope: 'group:A' },
        { scope: 'group:' },
        { scope: 'private' },
        { scope: 'public' },
        { scope: '' },
        {},
    ];
    let recordSame = true;
    for (const window of [undefined, 'private', 'group:A', 'group:B']) {
        for (const record of recordCases) {
            if (recallScope.recordVisible(record, window) !== injectScope.recordVisible(record, window)) {
                recordSame = false;
                fail.push(`recordVisible(${JSON.stringify(record)}, ${JSON.stringify(window)}) 两侧不一致`);
            }
        }
    }
    check(recordSame, 'recordVisible 对核心行（scope=group + scopeGroup）与旧数据口径两侧一致', 'recordVisible 两侧不一致');

    check(injectScope.recordVisible({ scope: 'group', scopeGroup: 'A' }, 'group:A') === true, '本群窗口看得到本群记录', '本群记录被过滤');
    check(injectScope.recordVisible({ scope: 'group', scopeGroup: 'B' }, 'group:A') === false, '甲群窗口看不到乙群记录', '乙群记录漏进甲群');
    check(injectScope.recordVisible({ scope: 'group', scopeGroup: '' }, 'group:A') === false, '缺群号的老群记录任何窗口都看不到（不猜归属）', '缺群号的老群记录漏出');
    check(injectScope.recordVisible({ scope: 'private' }, undefined) === true, '默认窗口看得到 private', '默认窗口丢了 private');
    check(injectScope.recordVisible({ scope: '' }, undefined) === true, '没有 scope 的老数据按 public 处理', '没有 scope 的老数据消失');
    check(injectScope.recordVisible({ scope: 'group', scopeGroup: 'A' }, undefined) === false, '默认窗口看不到任何群记忆', '默认窗口漏出群记忆');
    check(injectScope.visibleScopes('group:').length === 3 && !injectScope.visibleScopes('group:').some(s => s.startsWith('group:')), '空群 id 退回默认三档（不是万能 key）', '空群 id 变成了万能 key');
}

// ── 2. 会话元数据 → 窗口 scope（含 bot-core 真实 threadKey） ─────────────
{
    const groupKey = threadKeyOf({ platform: 'qq', botId: 'bot-self', chatType: 'group', chatId: '123', sender: { id: '456' } });
    check(injectScope.windowScopeOf({ threadKey: groupKey }) === 'group:123', 'bot-core 群 threadKey 解析成本群窗口 group:<chatId>', `实际 ${injectScope.windowScopeOf({ threadKey: groupKey })}`);
    const groupKeyOtherSender = threadKeyOf({ platform: 'qq', botId: 'bot-self', chatType: 'group', chatId: '123', sender: { id: '789' } });
    check(injectScope.windowScopeOf({ threadKey: groupKeyOtherSender }) === 'group:123', '同群不同发送者的 threadKey 得到同一个群窗口（sender 不参与可见范围）', '同群不同 sender 得到不同窗口');
    const privateKey = threadKeyOf({ platform: 'qq', botId: 'bot-self', chatType: 'private', chatId: '777' });
    check(injectScope.windowScopeOf({ threadKey: privateKey }) === 'private', 'bot-core 私聊 threadKey 归默认私聊窗口', `实际 ${injectScope.windowScopeOf({ threadKey: privateKey })}`);

    check(injectScope.windowScopeOf({ chatType: 'group', chatId: 'A' }) === 'group:A', '宿主 session 元数据 chatType+chatId 能定群窗口', 'chatType+chatId 解析失败');
    check(injectScope.windowScopeOf({ agent: { session: { metadata: { chatType: 'group', chatId: 'F' } } } }) === 'group:F', 'agent.session.metadata 里的群会话元数据也能定群窗口', 'agent.session.metadata 解析失败');
    check(injectScope.windowScopeOf({ metadata: { chatType: 'group', chatId: 'B' } }) === 'group:B', 'metadata 里的群会话元数据也能定群窗口', 'metadata 解析失败');
    check(injectScope.windowScopeOf({ agent: { session: { groupId: 'C' } } }) === 'group:C', 'groupId 元数据能定群窗口', 'groupId 解析失败');
    check(injectScope.windowScopeOf({ scope: 'group:D' }) === 'group:D', '显式 scope 元数据能定群窗口', '显式 scope 解析失败');
    check(injectScope.windowScopeOf({}) === undefined, '桌面/未知会话退回默认三档（不猜群）', '桌面会话被猜成群');
    check(injectScope.windowScopeOf({ chatType: 'private', chatId: 'u1' }) === 'private', '私聊会话窗口是 private（可见面仍是默认三档）', '私聊窗口解析失败');

    // 负向：空/坏 id 与冲突元数据必须安全降级。
    check(injectScope.windowScopeOf({ chatType: 'group', chatId: '' }) === undefined, '群聊但 chatId 为空 → 默认三档', '空 chatId 仍产出群窗口');
    check(injectScope.windowScopeOf({ chatType: 'group', chatId: '   ', sender: { id: 'u1' } }) === undefined, '空群 id 不拿 sender 顶包', 'sender 被当成群 id');
    check(injectScope.windowScopeOf({ scope: 'group:' }) === undefined, 'scope=group: 空 id → 默认三档', '空 group scope 成为万能 key');
    check(injectScope.windowScopeOf({ chatType: 'group' }) === undefined, '只有群类型没有群 id → 默认三档', '无 id 群会话仍产出群窗口');
    check(injectScope.windowScopeOf({ chatType: 'private', scope: 'group:A' }) === undefined, '私聊与群 scope 冲突 → 默认三档（不把群记忆带进私聊）', '冲突元数据仍产出群窗口');
    check(injectScope.windowScopeOf({ chatType: 'group', chatId: 'A', scope: 'group:B' }) === undefined, '两个群 id 冲突 → 默认三档', '冲突群 id 仍任选一个');
}

// ── 3. Injection.render 按 scope 白名单过滤，隐藏有计数说明 ─────────────
{
    const records = new Map([
        ['a', { id: 'a', category: 'event', text: '甲群约定周六爬山', createdAt: 1700000000000, timesSaid: 1, revisions: 0, by: 'model', salience: 80, scope: 'group', scopeGroup: 'A' }],
        ['b', { id: 'b', category: 'event', text: '乙群约定周日看展', createdAt: 1700000000000, timesSaid: 1, revisions: 0, by: 'model', salience: 80, scope: 'group', scopeGroup: 'B' }],
        ['p', { id: 'p', category: 'preference', text: '用户在私聊里说怕高', createdAt: 1700000000000, timesSaid: 1, revisions: 0, by: 'model', salience: 80, scope: 'private' }],
        ['l', { id: 'l', category: 'event', text: '旧群记忆没有群号', createdAt: 1700000000000, timesSaid: 1, revisions: 0, by: 'model', salience: 80, scope: 'group', scopeGroup: '' }],
    ]);
    const pinned = ['a', 'b', 'p', 'l'];
    const logs = [];
    const log = {
        info: (format, ...args) => logs.push(String(format).replace(/%[sd]/g, () => String(args.shift() ?? ''))),
        warn() {}, error() {}, debug() {},
    };
    const sources = new Proxy({
        audit: () => ({ available: true, pinned: () => pinned.map(id => ({ id })) }),
        core: () => ({
            available: true,
            getFact: id => records.get(id),
            canRecall: () => true,
            listFacts: () => [],
            originOf: () => undefined,
            recentTimeline: () => [],
            dueForResurfacing: () => [],
        }),
    }, { get: (target, key) => (key in target ? target[key] : () => undefined) });
    const injection = new Injection({ settings: injectConfig({}), log, sources, now: () => 1700000000000 });
    const planOf = scope => injection.plan({ query: '', at: 1700000000000, ...(scope === undefined ? {} : { scope }) });

    const inA = planOf('group:A');
    check(inA.ids.includes('mem:a'), '甲群窗口装得下本群钉住记忆', JSON.stringify(inA.ids));
    check(inA.ids.includes('mem:p'), '甲群窗口仍装得下 private（她记得你）', JSON.stringify(inA.ids));
    check(!inA.ids.includes('mem:b'), '甲群窗口看不到乙群记忆', JSON.stringify(inA.ids));
    check(!inA.ids.includes('mem:l'), '缺群号的老群记忆不给任何窗口', JSON.stringify(inA.ids));
    check(inA.hidden.some(item => item.id === 'mem:b') && inA.hidden.some(item => item.id === 'mem:l'), '被隐藏的条目有 hidden 明细', JSON.stringify(inA.hidden));
    check(inA.degradations.some(item => item.kind === 'scope-hidden' && item.note.includes('2')), '隐藏条数写进 degradation 说明', JSON.stringify(inA.degradations));
    check(!inA.degradations.some(item => item.note.includes('甲群') || item.note.includes('乙群')), '降级说明不泄露记忆正文', JSON.stringify(inA.degradations));

    const plain = planOf(undefined);
    check(!plain.ids.some(id => id === 'mem:a' || id === 'mem:b' || id === 'mem:l'), '默认窗口看不到任何群记忆', JSON.stringify(plain.ids));
    check(plain.ids.includes('mem:p'), '默认窗口看得到 private', JSON.stringify(plain.ids));
    check(plain.hidden.length === 3, '默认窗口隐藏 3 条群记忆并计数', String(plain.hidden.length));

    const empty = planOf('group:');
    check(!empty.ids.some(id => id === 'mem:a' || id === 'mem:b'), '空群 id 退回默认窗口，不拉任何群记忆', JSON.stringify(empty.ids));
    check(!logs.join('\n').includes('甲群约定') && !logs.join('\n').includes('乙群约定'), '注入日志不泄露记忆正文', logs.join('\n'));
}

// ── 4. 源码层接线与负向探针 ─────────────────────────────────────────────
{
    const injectIndex = readFileSync(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/index.js`, 'utf8');
    const injectService = readFileSync(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/service.js`, 'utf8');
    const injectBlocks = readFileSync(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/blocks.js`, 'utf8');
    const dedupeService = readFileSync(`${ONDRA}/cordis-plugin-ondra-inject-dedupe/lib/service.js`, 'utf8');
    const recallService = readFileSync(`${ONDRA}/cordis-plugin-ondra-memory-recall/lib/service.js`, 'utf8');

    check(injectIndex.includes("from './scope.js'") && injectIndex.includes('windowScopeOf(context)'), 'prompt-inject 从会话上下文解析窗口 scope', 'index.js 未解析窗口 scope');
    check(/dedupe\.begin\(\{ \.\.\.request/.test(injectIndex) || /scope/.test(injectIndex), 'prompt-inject 把 scope 放进请求交给去重/渲染', 'index.js 请求未带 scope');
    check(injectBlocks.includes('scope: windowScope') || /scope:\s*windowScope/.test(injectBlocks), 'gather 把窗口 scope 传给 recall.search', 'blocks.js 未把 scope 传给召回');
    check(injectBlocks.includes('visibleScopes(windowScope)'), 'gather 的 listFacts/dueForResurfacing 用 visibleScopes 进查询条件', 'blocks.js 未用 visibleScopes');
    check(!injectService.includes("row.scope === 'group'"), 'prompt-inject 不再一刀切跳过 group', 'service.js 仍保留 row.scope === group');
    check(injectService.includes('recordVisible(row, windowScope)'), 'prompt-inject 按 scope 白名单过滤候选', 'service.js 未用 recordVisible');
    check(!/scopes:\s*\['private',\s*'owner',\s*'public'\]/.test(injectService + injectBlocks), 'prompt-inject 接线处不硬编码三档数组', '出现硬编码三档数组');
    check(dedupeService.includes('request?.scope'), '去重服务透传 request.scope', '去重服务未透传 scope');
    check(recallService.includes('this.loadCorpus(windowScope'), 'memory-recall 按 windowScope 读语料', 'loadCorpus 未按 windowScope');
    check(recallService.includes('this.ensureIndex(corpus, at, windowScope)'), 'memory-recall 索引缓存按 windowScope 建键', 'ensureIndex 未按 windowScope');
    check(recallService.includes('this.lookupIndex(corpus, grams, at)'), 'lookupIndex 路径复用按 windowScope 读出的语料', 'lookupIndex 路径未复用窗口语料');

    // 负向探针：如果恢复成「硬编码三档」或「一刀切 group」，门禁会判红。
    const badOldFilter = "if (!core.canRecall(row, at, {respectPool:this.settings.respectPool}) || row.scope === 'group') continue;";
    check(!injectService.includes(badOldFilter), '反证：旧的 group 一刀切写法已消失', '旧的 group 一刀切写法仍在');
    const badHardcode = "scopes: ['private', 'owner', 'public']";
    check(!(injectService + injectBlocks).includes(badHardcode), '反证：硬编码三档写法不在接线处', '接线处出现硬编码三档');
}

if (fail.length > 0) {
    console.error(`FAIL 群聊回看与权限接线门禁：${fail.length} 项不合规 / ${ok.length} 项通过`);
    for (const line of fail) console.error(`  - ${line}`);
    process.exit(1);
}
console.log(`OK 群聊回看与权限接线门禁通过（${ok.length} 项断言：scope 镜像对拍 / 元数据解析 / 白名单过滤计数 / 接线与反证）`);
process.exit(0);
