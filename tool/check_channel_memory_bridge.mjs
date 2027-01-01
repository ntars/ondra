#!/usr/bin/env node
/**
 * 通道对话（bot-core → ondra-dialogue）记忆读写桥接门禁（D-11 剩余项）。
 *
 * 为什么单独一道：宿主桌面会话通过 `session/event` 接入了 prompt-inject 与 memory-intake，
 * 而外部通道（QQ/微信/飞书/钉钉/企微）经 bot-core 调 `ondra-dialogue.turn()`，既不发射
 * `session/event` 也不调用 intake。只修读取侧或只修写入侧都会留下「群里读不到/记不住」或
 * 「记了但读不回」的半截链路。本门禁钉住：
 *
 * 1. prompt-inject 能从 `request.context`（含 bot-core `threadKey`）解析窗口 scope，
 *    显式 scope 仍优先；群窗口只读本群 + 默认三档，私聊/未知窗口不读群；
 * 2. dialogue 通道回合把注入正文并入 `tail`（稳定前缀不动），按真实字段传查询/会话/角色，
 *    `inject.budget` 仍写新格式 `session=… persona=…`；无 `threadKey` 的桌面回合不接入；
 * 3. 成功收尾才把整轮交给 memory-intake（带真实 `threadKey` 元数据，scope 由 intake 解析），
 *    fire-and-forget 不阻塞回复，同一轮不重复写入，失败/中止不写；
 * 4. 端到端读写：allowGroup=true 群聊落 `scope='group'` + `scopeGroup=<群id>`、私聊落 `private`，
 *    群窗口读回本群、跨群与私聊窗口看不到群事实；allowGroup=false 仍按红线拒绝提炼；
 * 5. 源码接线与反证：删掉任一接线点（context 透传 / tail 并入 / 提交分支写记忆 / 去重）
 *    门禁必须判红。
 *
 * 用法：node tool/check_channel_memory_bridge.mjs
 */
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';

const ROOT = new URL('..', import.meta.url).pathname.replace(/\/$/, '');
const ONDRA = `${ROOT}/plugin-profile/node_modules/@ondra`;

const fail = [];
const ok = [];
function check(condition, passText, failText) {
    if (condition) ok.push(passText);
    else fail.push(failText);
}

const { SqliteStore } = await import(`${ONDRA}/cordis-plugin-ondra-store-sqlite/lib/port.js`);
const { MemoryRepository } = await import(`${ONDRA}/cordis-plugin-ondra-memory-core/lib/repository.js`);
const { completeConfig: memorySettings } = await import(`${ONDRA}/cordis-plugin-ondra-memory-core/lib/settings.js`);
const { MemoryExtractor } = await import(`${ONDRA}/cordis-plugin-ondra-memory-extract/lib/service.js`);
const { completeConfig: extractSettings } = await import(`${ONDRA}/cordis-plugin-ondra-memory-extract/lib/settings.js`);
const { apply: intake } = await import(`${ONDRA}/cordis-plugin-ondra-memory-intake/lib/index.js`);
const { RecallRepository } = await import(`${ONDRA}/cordis-plugin-ondra-memory-recall/lib/service.js`);
const { completeConfig: recallSettings } = await import(`${ONDRA}/cordis-plugin-ondra-memory-recall/lib/settings.js`);
const { Injection } = await import(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/service.js`);
const { completeConfig: injectSettings } = await import(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/settings.js`);
const { Dialogue } = await import(`${ONDRA}/cordis-plugin-ondra-dialogue/lib/service.js`);
const { completeConfig: dialogueSettings } = await import(`${ONDRA}/cordis-plugin-ondra-dialogue/lib/settings.js`);
const { threadKeyOf } = await import(`${ONDRA}/cordis-plugin-ondra-bot-core/lib/event.js`);

const NOW = Date.UTC(2026, 11, 7, 8, 0, 0);
const PERSONA = 'alice';
const STABLE = '稳定人格前缀-不得改动';
const GROUP_A = threadKeyOf({ platform: 'qq', botId: 'bot', chatType: 'group', chatId: 'A', sender: { id: 'u1' } });
const GROUP_B = threadKeyOf({ platform: 'qq', botId: 'bot', chatType: 'group', chatId: 'B', sender: { id: 'u2' } });
const PRIVATE = threadKeyOf({ platform: 'qq', botId: 'bot', chatType: 'private', chatId: 'u1' });

function formatLine(format, args) {
    let index = 0;
    return String(format).replace(/%[sd]/g, () => String(args[index++] ?? ''));
}
function makeLog() {
    const lines = [];
    const push = level => (format, ...args) => lines.push(`${level}: ${formatLine(format, args)}`);
    return { lines, info: push('info'), warn: push('warn'), error: push('error'), debug: push('debug') };
}
const candidate = (text, quote) => ({
    text, subject: 'user', category: 'event', kind: 'episode',
    evidence: [{ quote, messageIndex: 0, source: 'USER' }],
});
const conversationIdOf = threadKey => `bot-${createHash('sha256').update(threadKey).digest('hex').slice(0, 60)}`;

function rig({ allowGroup = false, answer, reply = '好。' } = {}) {
    const root = mkdtempSync(join(tmpdir(), 'ondra-channel-gate-'));
    const db = new DatabaseSync(':memory:');
    const store = new SqliteStore(db, ':memory:', ':memory:', {}, true);
    let at = NOW;
    const now = () => at;
    const log = makeLog();
    const extractRequests = [];
    const core = new MemoryRepository(store, memorySettings({}), log, now, { activePersona: () => PERSONA });
    assert.deepEqual(core.ensure(), []);
    const extract = new MemoryExtractor({
        core: () => core,
        settings: extractSettings({ allowGroup, maxInputChars: 500 }),
        log, now,
        gateway: () => ({
            available: true,
            async complete(input) {
                extractRequests.push(input);
                const value = answer ? await answer(input, extractRequests.length) : { facts: [] };
                return { text: typeof value === 'string' ? value : JSON.stringify(value) };
            },
        }),
    });
    const services = new Map([
        ['ondra-memory-core', core],
        ['ondra-memory-extract', extract],
        ['ondra-path-layout', { fileIn: (_, name) => join(root, name), prepareFile: () => {} }],
    ]);
    const ctx = {
        get: key => services.get(key),
        logger: () => log,
        effect: fn => {
            const off = fn();
            return typeof off === 'function' ? off : () => {};
        },
        on: () => () => {},
        provide: (key, value) => { services.set(key, value); return () => {}; },
    };
    intake(ctx, { batchSize: 1, idleMinutes: 0, verbose: false });
    const intakeService = services.get('ondra-memory-intake');
    const ingestCalls = [];
    const originalIngest = intakeService.ingest.bind(intakeService);
    intakeService.ingest = (...args) => {
        ingestCalls.push(args);
        return originalIngest(...args);
    };
    const recall = new RecallRepository(core, undefined, undefined, undefined, recallSettings({}), log, now, () => undefined);
    const pinned = [];
    const sources = new Proxy({
        audit: () => ({ available: true, pinned: () => pinned.map(id => ({ id })) }),
        core: () => core,
        recall: () => recall,
    }, { get: (target, key) => (key in target ? target[key] : () => undefined) });
    const injection = new Injection({ settings: injectSettings({}), log, sources, now });
    const renderRequests = [];
    const originalRender = injection.render.bind(injection);
    injection.render = request => {
        renderRequests.push(request);
        return originalRender(request);
    };
    const gatewayRequests = [];
    let failGateway = false;
    const gateway = {
        available: true,
        async *stream({ messages }) {
            if (failGateway) throw new Error('上游炸了');
            gatewayRequests.push(messages.map(message => ({ role: message.role, content: message.content })));
            yield { type: 'text-delta', text: reply };
            yield { type: 'finish', reason: { kind: 'stop' } };
        },
    };
    const dialogue = new Dialogue({
        settings: dialogueSettings({ includePersona: false, includeWorldbook: false }),
        log, now,
        gateway: () => gateway,
        protocol: () => undefined,
        assemble: () => undefined,
        worldbook: () => undefined,
        life: () => undefined,
        lexicon: () => undefined,
        firstMeet: () => undefined,
        inject: () => injection,
        intake: () => intakeService,
        personaId: () => PERSONA,
    });
    const begun = new Set();
    async function channelTurn({ text, threadKey, messageId, platform = 'qq' }) {
        at += 5000;
        const conversationId = conversationIdOf(threadKey);
        if (!begun.has(conversationId)) {
            begun.add(conversationId);
            dialogue.begin({ id: conversationId, makeDefault: false, stable: [{ id: 'persona', text: STABLE, source: 'persona' }] });
        }
        for await (const _frame of dialogue.turn({
            conversationId, owner: false, text, threadKey, platform, messageId,
            sender: { id: 'u1', name: '甲' }, kind: 'text', at,
        })) { /* 消费帧 */ }
        await new Promise(resolve => setTimeout(resolve, 15));
        return conversationId;
    }
    const close = () => {
        store.close();
        rmSync(root, { recursive: true, force: true });
    };
    return {
        core, log, injection, renderRequests, gatewayRequests, ingestCalls, extractRequests,
        dialogue, pinned, channelTurn, close,
        setFailGateway: value => { failGateway = value; },
        add: (text, extra = {}) => core.addFact({ text, category: 'event', kind: 'episode', salience: 80, by: 'model', ...extra }),
        render: (query, scope) => injection.render({ query, at: now(), ...(scope === undefined ? {} : { scope }) }).text,
    };
}

// ── 1. prompt-inject：request.context 解析窗口 scope，显式 scope 优先 ─────
{
    const h = rig();
    h.pinned.push(
        h.add('甲群约定周六爬山', { scope: 'group', scopeGroup: 'A' }).id,
        h.add('乙群约定周日看展', { scope: 'group', scopeGroup: 'B' }).id,
        h.add('用户在私聊里说怕高', { scope: 'private' }).id,
    );
    const byContext = (threadKey, extra = {}) => h.injection.render({
        query: '约定', at: NOW, sessionId: 's-1', personaId: 'p-1',
        ...(threadKey === undefined ? {} : { context: { threadKey } }),
        ...extra,
    }).text;
    const inA = byContext(GROUP_A);
    check(inA.includes('甲群约定周六爬山') && !inA.includes('乙群约定周日看展') && inA.includes('用户在私聊里说怕高'),
        'prompt-inject 从 context.threadKey 解析群 A 窗口（本群 + 默认三档，不跨群）', inA);
    const inB = byContext(GROUP_B);
    check(inB.includes('乙群约定周日看展') && !inB.includes('甲群约定周六爬山'),
        '群 B 窗口只读本群，不读群 A', inB);
    const inPrivate = byContext(PRIVATE);
    check(inPrivate.includes('用户在私聊里说怕高') && !inPrivate.includes('甲群约定周六爬山') && !inPrivate.includes('乙群约定周日看展'),
        '私聊 threadKey 窗口只读默认三档，不读任何群记忆', inPrivate);
    const noContext = byContext(undefined);
    check(!noContext.includes('甲群约定周六爬山') && !noContext.includes('乙群约定周日看展') && noContext.includes('用户在私聊里说怕高'),
        '无 context 的默认窗口不读群记忆', noContext);
    const explicitWins = h.injection.render({
        query: '约定', at: NOW, scope: 'private', context: { threadKey: GROUP_A },
    }).text;
    check(!explicitWins.includes('甲群约定周六爬山') && explicitWins.includes('用户在私聊里说怕高'),
        '显式 scope 优先于 context（不因 context 是群窗口就漏群记忆）', explicitWins);

    const budget = h.log.lines.map(line => line.replace(/^[a-z]+: /, '')).find(line => line.startsWith('inject.budget='));
    check(budget !== undefined && budget.includes(' session=s-1 persona=p-1'),
        'prompt-inject 注入账仍写新格式 session/persona（通道会话可归属）', String(budget));
    check(!h.log.lines.join('\n').includes('甲群约定周六爬山'), '注入日志不泄露记忆正文', h.log.lines.join('\n'));
    h.close();
}

// ── 2. dialogue 通道读写端到端（读取 / allowGroup 红线 / 写入落库 / 失败不写 / 去重） ──
{
    const textA = '甲群约定周六爬山';
    const textB = '乙群约定周日看展';
    const textP = '用户在私聊里说怕高';
    const h = rig({
        allowGroup: true,
        answer: input => {
            const body = input.messages[0].content;
            const quote = body.includes(textA) ? textA : body.includes(textB) ? textB : textP;
            return { facts: [candidate(quote, quote)] };
        },
    });
    h.pinned.push(
        h.add(textA, { scope: 'group', scopeGroup: 'A' }).id,
        h.add(textB, { scope: 'group', scopeGroup: 'B' }).id,
        h.add(textP, { scope: 'private' }).id,
    );
    const convA = await h.channelTurn({ text: '周六有什么安排', threadKey: GROUP_A, messageId: 'g-a-1' });
    const messages = h.gatewayRequests.at(-1);
    check(messages[0].content === STABLE && messages.at(-1).content === '周六有什么安排',
        '通道回合稳定前缀不变、本轮输入仍在最后', JSON.stringify(messages.map(m => m.content)));
    const tail = messages.find(message => message.role === 'system' && message.content.includes(textA));
    check(tail !== undefined && !tail.content.includes(textB) && tail.content.includes(textP),
        '通道群聊注入正文进入易变段：读本群 + 默认三档，不读别群', JSON.stringify(messages.map(m => m.content)));
    check(h.renderRequests.at(-1)?.query === '周六有什么安排' &&
        h.renderRequests.at(-1)?.sessionId === convA &&
        h.renderRequests.at(-1)?.personaId === PERSONA &&
        h.renderRequests.at(-1)?.context?.threadKey === GROUP_A &&
        h.renderRequests.at(-1)?.scope === undefined,
    '通道注入按真实字段传 query/sessionId/personaId/context，scope 交给 prompt-inject 解析',
    JSON.stringify(h.renderRequests.at(-1)));
    const budget = h.log.lines.map(line => line.replace(/^[a-z]+: /, '')).find(line => line.startsWith('inject.budget='));
    check(budget !== undefined && budget.includes(` session=${convA} persona=${PERSONA}`),
        '通道会话的 inject.budget 写新格式 session/persona', String(budget));

    const rows = h.core.listFacts({ state: 'active', limit: 20 });
    const rowA = rows.find(row => row.text === textA);
    const rowB = rows.find(row => row.text === textB);
    const rowP = rows.find(row => row.text === textP);
    check(rowA?.scope === 'group' && rowA?.scopeGroup === 'A' &&
        rowB?.scope === 'group' && rowB?.scopeGroup === 'B' &&
        rowP?.scope === 'private' && rowP?.scopeGroup === '',
    '通道写入落库：群聊 scope=group + scopeGroup，私聊 private 且无群号',
    JSON.stringify(rows.map(row => [row.text, row.scope, row.scopeGroup])));
    check(h.ingestCalls[0]?.[0]?.threadKey === GROUP_A &&
        h.ingestCalls[0]?.[0]?.historyOwner?.personaId === PERSONA &&
        h.ingestCalls[0]?.[0]?.historyOwner?.sessionId === convA &&
        h.ingestCalls[0]?.[0]?.turnId === `${convA}#g-a-1`,
    '通道写入带真实 threadKey / personaId / sessionId / turnId', JSON.stringify(h.ingestCalls[0]?.[0]));

    // 写入后读回：群 A 窗口可见本群，跨群/私聊不可见；通道私聊回合也看不到群事实。
    const inA = h.render('约定', 'group:A');
    check(inA.includes(textA) && !inA.includes(textB) && inA.includes(textP),
        '写入后群 A 窗口读回本群事实（跨群不可见）', inA);
    const inPrivate = h.render('约定', 'private');
    check(!inPrivate.includes(textA) && !inPrivate.includes(textB) && inPrivate.includes(textP),
        '写入后私聊窗口看不到任何群事实', inPrivate);
    await h.channelTurn({ text: '私聊再问', threadKey: PRIVATE, messageId: 'p-1' });
    const privateTail = h.gatewayRequests.at(-1).find(message => message.role === 'system' && message.content.includes(textP));
    check(privateTail !== undefined && !privateTail.content.includes(textA) && !privateTail.content.includes(textB),
        '通道私聊回合的注入正文不读群事实', JSON.stringify(h.gatewayRequests.at(-1).map(m => m.content)));

    // 同一轮重复调用不重复写；不同 messageId 正常再写一次。
    const before = h.ingestCalls.length;
    await h.channelTurn({ text: textA, threadKey: GROUP_A, messageId: 'g-a-1' });
    check(h.ingestCalls.length === before, '同一 threadKey + messageId 不重复写入 memory-intake',
        `${before} → ${h.ingestCalls.length}`);
    await h.channelTurn({ text: textA, threadKey: GROUP_A, messageId: 'g-a-2' });
    check(h.ingestCalls.length === before + 1, '不同 messageId 正常各写一次', `${before} → ${h.ingestCalls.length}`);

    // 失败轮次不写、不提交历史。
    const committed = h.dialogue.historyOf(convA).length;
    const beforeFail = h.ingestCalls.length;
    h.setFailGateway(true);
    await h.channelTurn({ text: '失败的一轮', threadKey: GROUP_A, messageId: 'g-a-fail' });
    check(h.ingestCalls.length === beforeFail && h.dialogue.historyOf(convA).length === committed,
        '通道回合失败不提交历史、不写记忆', `${beforeFail} → ${h.ingestCalls.length}`);
    h.setFailGateway(false);
    h.close();
}
{
    const text = '甲群约定周六爬山';
    const denied = rig({ allowGroup: false, answer: () => ({ facts: [candidate(text, text)] }) });
    await denied.channelTurn({ text, threadKey: GROUP_A, messageId: 'g-a-1' });
    check(denied.ingestCalls.length === 1 && denied.extractRequests.length === 0 && denied.core.countFacts() === 0,
        '通道群聊 allowGroup=false 保持准入红线：交 intake 但不提炼、不落 private',
        JSON.stringify({ ingest: denied.ingestCalls.length, extract: denied.extractRequests.length, facts: denied.core.countFacts() }));
    denied.close();
}
{
    const h = rig();
    const conv = await h.channelTurn({ text: '桌面外的一轮', threadKey: GROUP_A, messageId: 'd-1' });
    const beforeRender = h.renderRequests.length;
    const beforeIngest = h.ingestCalls.length;
    h.dialogue.begin({ id: 'desktop-1', makeDefault: false, stable: [{ id: 'persona', text: STABLE, source: 'persona' }] });
    for await (const _frame of h.dialogue.turn({
        conversationId: 'desktop-1', owner: false, text: '桌面回合',
        tail: [{ id: 'clock', text: '现在是晚上', order: 1 }],
    })) { /* 消费帧 */ }
    await new Promise(resolve => setTimeout(resolve, 15));
    const messages = h.gatewayRequests.at(-1);
    check(h.renderRequests.length === beforeRender && h.ingestCalls.length === beforeIngest &&
        messages.length === 3 && messages[1].content === '现在是晚上',
    '无 threadKey 的桌面回合不接入通道注入/写入，调用方 tail 保持原样',
    JSON.stringify({ render: h.renderRequests.length, ingest: h.ingestCalls.length, messages }));
    check(conv !== 'desktop-1', '通道会话与桌面会话编号互不混用', conv);
    h.close();
}

// ── 3. 源码接线与反证 ────────────────────────────────────────────────────
{
    const dialogueIndex = readFileSync(`${ONDRA}/cordis-plugin-ondra-dialogue/lib/index.js`, 'utf8');
    const dialogueService = readFileSync(`${ONDRA}/cordis-plugin-ondra-dialogue/lib/service.js`, 'utf8');
    const injectService = readFileSync(`${ONDRA}/cordis-plugin-ondra-prompt-inject/lib/service.js`, 'utf8');
    const botCoreService = readFileSync(`${ONDRA}/cordis-plugin-ondra-bot-core/lib/service.js`, 'utf8');

    check(/inject: \(\) => ctx\.get\('ondra-prompt-inject'\)/.test(dialogueIndex) &&
        /intake: \(\) => ctx\.get\('ondra-memory-intake'\)/.test(dialogueIndex) &&
        /ondra-persona-core/.test(dialogueIndex) && /ondra-persona-loader/.test(dialogueIndex),
    'dialogue 装配用取值函数接入 prompt-inject / memory-intake / persona',
    'dialogue index 缺少通道记忆依赖');

    const hasContextScope = source => source.includes('windowScopeOf(request?.context)') &&
        source.includes('explicitScope !== undefined');
    check(hasContextScope(injectService), 'prompt-inject 从 request.context 解析窗口 scope（显式 scope 优先）',
        'prompt-inject 未从 context 解析 scope');
    check(!hasContextScope(injectService.replace('windowScopeOf(request?.context)', 'undefined')),
        '反证：删掉 context 解析，scope 接线断言会判红', 'context 解析断言对缺失不敏感');

    const hasInjectCall = source => source.includes('inject.render({') &&
        source.includes('query:') && source.includes('context,') &&
        source.includes('sessionId: conversation.id') && source.includes('personaId: this.channelPersonaId()');
    check(hasInjectCall(dialogueService), 'dialogue 通道注入调用传真实 query/context/sessionId/personaId',
        'dialogue 注入调用缺字段');
    check(!hasInjectCall(dialogueService.replace('                context,\n', '')),
        '反证：删掉 context 透传，注入接线断言会判红', '注入接线断言对缺 context 不敏感');

    const memoryAt = dialogueService.indexOf('const memoryText = this.channelMemoryText(input, conversation);');
    const tailsAt = dialogueService.indexOf('const tails = orderTails([');
    const buildAt = dialogueService.indexOf('const messages = buildMessages({');
    check(memoryAt > 0 && tailsAt > memoryAt && buildAt > tailsAt &&
        dialogueService.includes("id: 'memory'") && dialogueService.includes('joinTails(tails)'),
    '注入正文在 buildMessages 之前并入 tail（不改冻结前缀）', '注入正文未接入 buildMessages 前的 tail');
    check(!/windowScopeOf\s*\(|scopeDecisionOf\s*\(/.test(dialogueService),
        'dialogue 不复制第二套 scope 解析（交给 prompt-inject / memory-intake 各自解析）',
        'dialogue 出现了 scope 解析副本');

    const commitAt = dialogueService.indexOf("if (stop === 'stop' || stop === 'length')");
    const recordAt = dialogueService.indexOf('this.recordChannelTurn(input, conversation, collected)');
    const discardAt = dialogueService.indexOf('this.discarded += 1');
    check(commitAt > 0 && recordAt > commitAt && recordAt < discardAt,
        '通道写入在整轮提交分支内、作废分支之前', `commit=${commitAt} record=${recordAt} discard=${discardAt}`);
    const hasDedupe = source => source.includes('if (recorded.has(turnKey))');
    check(hasDedupe(dialogueService) &&
        dialogueService.includes('intake.ingest(turn, sinceLastTurn)') &&
        !/await\s+intake\.ingest/.test(dialogueService),
    '通道写入 fire-and-forget（不 await）且同一轮去重', '通道写入被 await 或缺少去重');
    check(!hasDedupe(dialogueService.replace('if (recorded.has(turnKey))', 'if (false)')),
        '反证：删掉去重判断，源码断言会判红', '去重断言对缺失不敏感');

    check(botCoreService.includes('threadKey: event.threadKey') &&
        botCoreService.includes('platform: event.platform') &&
        botCoreService.includes('messageId: event.messageId'),
    'bot-core 把真实 threadKey/platform/messageId 交给 dialogue（桥接输入不断）',
    'bot-core 入参缺通道元数据');
}

if (fail.length > 0) {
    console.error(`FAIL 通道记忆读写桥接门禁：${fail.length} 项不合规 / ${ok.length} 项通过`);
    for (const line of fail) console.error(`  - ${line}`);
    process.exit(1);
}
console.log(`OK 通道记忆读写桥接门禁通过（${ok.length} 项断言：context scope 解析 / 通道读写落库 / allowGroup 红线 / 失败不写 / 去重 / 接线反证）`);
process.exit(0);
