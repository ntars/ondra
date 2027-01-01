import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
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
import { Dialogue } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-dialogue/lib/service.js';
import { completeConfig as dialogueSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-dialogue/lib/settings.js';
import { BotCore } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-bot-core/lib/service.js';
import { threadKeyOf } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-bot-core/lib/event.js';
import { FakeBotPlatform } from './support/fake_bot_platform.mjs';

const NOW = Date.UTC(2026, 11, 7, 8, 0, 0);
const PERSONA = 'alice';
const STABLE = '稳定人格前缀-不得改动';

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

function conversationIdOf(threadKey) {
  return `bot-${createHash('sha256').update(threadKey).digest('hex').slice(0, 60)}`;
}

function rig(t, { allowGroup = false, dedupe = false, answer, reply = '好。' } = {}) {
  const root = mkdtempSync(join(tmpdir(), 'ondra-channel-bridge-'));
  const db = new DatabaseSync(':memory:');
  const store = new SqliteStore(db, ':memory:', ':memory:', {}, true);
  t.after(() => {
    store.close();
    rmSync(root, { recursive: true, force: true });
  });
  let at = NOW;
  const now = () => at;
  const log = makeLog();
  const extractRequests = [];
  const core = new MemoryRepository(store, memorySettings({}), log, now, {
    activePersona: () => PERSONA,
  });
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
  const dedupeRepo = dedupe ? new DedupeRepository(core, dedupeSettings({}), log, now) : undefined;
  const services = new Map([
    ['ondra-memory-core', core],
    ['ondra-memory-extract', extract],
    ['ondra-path-layout', { fileIn: (_, name) => join(root, name), prepareFile: () => {} }],
  ]);
  if (dedupeRepo) services.set('ondra-memory-dedupe', dedupeRepo);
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
  const gateway = {
    available: true,
    async *stream({ messages }) {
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
  async function channelTurn({ text, threadKey, messageId, platform = 'qq', signal }) {
    at += 5000;
    const conversationId = conversationIdOf(threadKey);
    if (!begun.has(conversationId)) {
      begun.add(conversationId);
      dialogue.begin({ id: conversationId, makeDefault: false, stable: [{ id: 'persona', text: STABLE, source: 'persona' }] });
    }
    let replyText = '';
    for await (const frame of dialogue.turn({
      conversationId, owner: false, text, threadKey, platform, messageId,
      sender: { id: 'u1', name: '甲' }, kind: 'text', at, ...(signal ? { signal } : {}),
    })) {
      if (frame.type === 'text-delta') replyText += frame.delta;
    }
    await new Promise(resolve => setTimeout(resolve, 15));
    return { conversationId, reply: replyText };
  }
  return {
    root, store, core, extract, dedupe: dedupeRepo, intake: intakeService, ingestCalls,
    recall, injection, renderRequests, pinned, log, dialogue, gatewayRequests,
    extractRequests, channelTurn, now,
    add: (text, extra = {}) => core.addFact({ text, category: 'event', kind: 'episode', salience: 80, by: 'model', ...extra }),
    render: (query, scope) => injection.render({ query, at: now(), ...(scope === undefined ? {} : { scope }) }).text,
  };
}

const GROUP_A = threadKeyOf({ platform: 'qq', botId: 'bot', chatType: 'group', chatId: 'A', sender: { id: 'u1' } });
const GROUP_B = threadKeyOf({ platform: 'qq', botId: 'bot', chatType: 'group', chatId: 'B', sender: { id: 'u2' } });
const PRIVATE = threadKeyOf({ platform: 'qq', botId: 'bot', chatType: 'private', chatId: 'u1' });

test('通道群聊轮次读取本群记忆：注入正文进入易变段，不读别群，稳定前缀不变', async t => {
  const h = rig(t);
  h.pinned.push(
    h.add('甲群约定周六爬山', { scope: 'group', scopeGroup: 'A' }).id,
    h.add('乙群约定周日看展', { scope: 'group', scopeGroup: 'B' }).id,
    h.add('用户在私聊里说怕高', { scope: 'private' }).id,
  );

  const first = await h.channelTurn({ text: '周六有什么安排', threadKey: GROUP_A, messageId: 'm-1' });
  assert.equal(first.reply, '好。');
  assert.equal(h.gatewayRequests.length, 1);
  const messages = h.gatewayRequests[0];
  assert.equal(messages[0].role, 'system');
  assert.equal(messages[0].content, STABLE);
  assert.equal(messages.at(-1).role, 'user');
  assert.equal(messages.at(-1).content, '周六有什么安排');
  const memoryTail = messages.find(message => message.role === 'system' && message.content.includes('甲群约定周六爬山'));
  assert.ok(memoryTail, JSON.stringify(messages.map(m => m.content)));
  assert.doesNotMatch(memoryTail.content, /乙群约定周日看展/);
  assert.match(memoryTail.content, /用户在私聊里说怕高/);

  // 注入请求按真实字段传：查询词、会话、角色、通道元数据（scope 由 prompt-inject 自己解析）。
  assert.equal(h.renderRequests.length, 1);
  assert.equal(h.renderRequests[0].query, '周六有什么安排');
  assert.equal(h.renderRequests[0].sessionId, first.conversationId);
  assert.equal(h.renderRequests[0].personaId, PERSONA);
  assert.equal(h.renderRequests[0].context.threadKey, GROUP_A);
  assert.equal(h.renderRequests[0].scope, undefined);

  // 注入账仍是新格式，session/persona 可被召回时间线解析归属。
  const budget = h.log.lines.map(line => line.replace(/^[a-z]+: /, '')).find(line => line.startsWith('inject.budget='));
  assert.ok(budget, h.log.lines.join('\n'));
  assert.match(budget, new RegExp(` session=${first.conversationId} persona=${PERSONA}$`));

  // 第二轮历史只追加，前缀一个字节都不变；注入段位于历史之后、本轮输入之前。
  const second = await h.channelTurn({ text: '那周日呢', threadKey: GROUP_A, messageId: 'm-2' });
  assert.equal(second.conversationId, first.conversationId);
  const secondMessages = h.gatewayRequests[1];
  assert.equal(secondMessages[0].content, STABLE);
  assert.equal(h.dialogue.prefixOf(first.conversationId).text, STABLE);
  assert.deepEqual(secondMessages.slice(1, 3).map(m => [m.role, m.content]), [
    ['user', '周六有什么安排'],
    ['assistant', '好。'],
  ]);
  assert.equal(secondMessages.at(-2).role, 'system');
  assert.match(secondMessages.at(-2).content, /甲群约定周六爬山/);
  assert.equal(secondMessages.at(-1).role, 'user');
  assert.equal(secondMessages.at(-1).content, '那周日呢');
});

test('通道私聊窗口不读任何群记忆，只读 private；无 threadKey 的桌面回合不接入通道记忆', async t => {
  const h = rig(t);
  h.pinned.push(
    h.add('甲群约定周六爬山', { scope: 'group', scopeGroup: 'A' }).id,
    h.add('乙群约定周日看展', { scope: 'group', scopeGroup: 'B' }).id,
    h.add('用户在私聊里说怕高', { scope: 'private' }).id,
  );

  const priv = await h.channelTurn({ text: '我有点怕高', threadKey: PRIVATE, messageId: 'p-1' });
  assert.equal(h.renderRequests.at(-1).context.threadKey, PRIVATE);
  assert.equal(h.renderRequests.at(-1).sessionId, priv.conversationId);
  const privMessages = h.gatewayRequests.at(-1);
  const privTail = privMessages.find(message => message.role === 'system' && message.content.includes('用户在私聊里说怕高'));
  assert.ok(privTail, JSON.stringify(privMessages.map(m => m.content)));
  assert.doesNotMatch(privTail.content, /甲群约定周六爬山|乙群约定周日看展/);

  // 桌面路径：不带 threadKey 的回合不请求注入、不写记忆，只保留调用方给的 tail。
  const beforeRender = h.renderRequests.length;
  const beforeIngest = h.ingestCalls.length;
  h.dialogue.begin({ id: 'desktop-1', makeDefault: false, stable: [{ id: 'persona', text: STABLE, source: 'persona' }] });
  let desktopReply = '';
  for await (const frame of h.dialogue.turn({
    conversationId: 'desktop-1', owner: false, text: '桌面随便聊聊',
    tail: [{ id: 'clock', text: '现在是晚上', order: 1 }],
  })) {
    if (frame.type === 'text-delta') desktopReply += frame.delta;
  }
  await new Promise(resolve => setTimeout(resolve, 15));
  assert.equal(desktopReply, '好。');
  assert.equal(h.renderRequests.length, beforeRender);
  assert.equal(h.ingestCalls.length, beforeIngest);
  const desktopMessages = h.gatewayRequests.at(-1);
  assert.deepEqual(desktopMessages.map(m => [m.role, m.content]), [
    ['system', STABLE],
    ['system', '现在是晚上'],
    ['user', '桌面随便聊聊'],
  ]);
});

test('通道群聊写入：allowGroup=true 落 group+scopeGroup，群窗口可读回、跨群与私聊不可见', async t => {
  const texts = {
    A: '甲群约定周六爬山',
    B: '乙群约定周日看展',
    P: '用户在私聊里说怕高',
  };
  const h = rig(t, {
    allowGroup: true,
    answer: input => {
      const body = input.messages[0].content;
      const quote = body.includes(texts.A) ? texts.A : body.includes(texts.B) ? texts.B : texts.P;
      return { facts: [candidate(quote, quote)] };
    },
  });

  await h.channelTurn({ text: texts.A, threadKey: GROUP_A, messageId: 'g-a-1' });
  await h.channelTurn({ text: texts.B, threadKey: GROUP_B, messageId: 'g-b-1' });
  await h.channelTurn({ text: texts.P, threadKey: PRIVATE, messageId: 'p-1' });

  const rows = h.core.listFacts({ state: 'active', limit: 20 });
  const byText = needle => rows.find(row => row.text.includes(needle));
  const rowA = byText(texts.A);
  const rowB = byText(texts.B);
  const rowP = byText(texts.P);
  assert.equal(rowA?.scope, 'group');
  assert.equal(rowA?.scopeGroup, 'A');
  assert.equal(rowB?.scope, 'group');
  assert.equal(rowB?.scopeGroup, 'B');
  assert.equal(rowP?.scope, 'private');
  assert.equal(rowP?.scopeGroup, '');

  // 写入时带的轮次元数据：turnId 含会话与消息 id、scope 元数据来自真实 threadKey。
  const turnArg = h.ingestCalls[0][0];
  assert.equal(turnArg.threadKey, GROUP_A);
  assert.equal(turnArg.historyOwner.personaId, PERSONA);
  assert.equal(turnArg.historyOwner.sessionId, conversationIdOf(GROUP_A));
  assert.match(turnArg.turnId, new RegExp(`^${conversationIdOf(GROUP_A)}#g-a-1$`));
  assert.deepEqual(turnArg.lines, [
    { role: 'user', text: texts.A },
    { role: 'assistant', text: '好。' },
  ]);
  assert.deepEqual(turnArg.exchange, {
    personaId: PERSONA,
    sessionId: conversationIdOf(GROUP_A),
    messageId: 'g-a-1',
  });

  // 读取侧白名单与写入侧一致：本群读回本群，跨群/私聊看不到群事实。
  h.pinned.push(rowA.id, rowB.id, rowP.id);
  const inA = h.render('约定', 'group:A');
  assert.match(inA, /甲群约定周六爬山/);
  assert.doesNotMatch(inA, /乙群约定周日看展/);
  assert.match(inA, /用户在私聊里说怕高/);
  const inB = h.render('约定', 'group:B');
  assert.match(inB, /乙群约定周日看展/);
  assert.doesNotMatch(inB, /甲群约定周六爬山/);
  const inPrivate = h.render('约定', 'private');
  assert.doesNotMatch(inPrivate, /甲群约定周六爬山|乙群约定周日看展/);
  assert.match(inPrivate, /用户在私聊里说怕高/);

  // 再走一次真实通道回合：甲群窗口只能看到甲群事实，私聊窗口看不到群事实。
  await h.channelTurn({ text: '再约一次', threadKey: GROUP_A, messageId: 'g-a-2' });
  const groupTurnMessages = h.gatewayRequests.at(-1);
  const groupTail = groupTurnMessages.find(message => message.role === 'system' && message.content.includes('甲群约定周六爬山'));
  assert.ok(groupTail);
  assert.doesNotMatch(groupTail.content, /乙群约定周日看展/);

  await h.channelTurn({ text: '私聊再问', threadKey: PRIVATE, messageId: 'p-2' });
  const privateTurnMessages = h.gatewayRequests.at(-1);
  const privateTail = privateTurnMessages.find(message => message.role === 'system' && message.content.includes('用户在私聊里说怕高'));
  assert.ok(privateTail);
  assert.doesNotMatch(privateTail.content, /甲群约定周六爬山|乙群约定周日看展/);
});

test('通道群聊 allowGroup=false 保持准入红线：不提炼、不落 private', async t => {
  const text = '甲群约定周六爬山';
  const h = rig(t, {
    allowGroup: false,
    answer: () => ({ facts: [candidate(text, text)] }),
  });
  await h.channelTurn({ text, threadKey: GROUP_A, messageId: 'g-a-1' });
  assert.equal(h.ingestCalls.length, 1);
  assert.equal(h.extractRequests.length, 0);
  assert.equal(h.core.countFacts(), 0);
  assert.equal(h.core.listFacts({ state: 'active', limit: 20 }).length, 0);
  assert.equal(h.render('约定', 'private').includes(text), false);
});

test('通道轮次失败或中止不写记忆', async t => {
  // 0) 先证明同一套 rig 的正常轮次确实会交给 intake（否则下面两条是空断言）。
  const h = rig(t);
  const ok = await h.channelTurn({ text: '正常的一轮', threadKey: GROUP_A, messageId: 'ok-1' });
  assert.equal(ok.reply, '好。');
  assert.equal(h.ingestCalls.length, 1);
  const committed = h.dialogue.historyOf(conversationIdOf(GROUP_A)).length;
  assert.equal(committed, 2);

  // 1) 上游抛错：整轮作废，不提交历史，也不交给 intake。
  let calls = 0;
  h.dialogue.deps.gateway = () => ({
    available: true,
    async *stream() {
      calls += 1;
      throw new Error('上游炸了');
    },
  });
  const failed = await h.channelTurn({ text: '失败的一轮', threadKey: GROUP_A, messageId: 'fail-1' });
  assert.equal(failed.reply, '');
  assert.equal(calls, 1);
  assert.equal(h.ingestCalls.length, 1);
  assert.equal(h.dialogue.historyOf(conversationIdOf(GROUP_A)).length, committed);

  // 2) 外部中止：同样不提交、不写入。
  const h2 = rig(t);
  const ok2 = await h2.channelTurn({ text: '正常的一轮', threadKey: GROUP_A, messageId: 'ok-2' });
  assert.equal(ok2.reply, '好。');
  assert.equal(h2.ingestCalls.length, 1);
  const controller = new AbortController();
  controller.abort();
  await h2.channelTurn({ text: '中止的一轮', threadKey: GROUP_A, messageId: 'abort-1', signal: controller.signal });
  assert.equal(h2.ingestCalls.length, 1);
  assert.equal(h2.dialogue.historyOf(conversationIdOf(GROUP_A)).length, 2);
  assert.equal(h2.core.listFacts().length, 0);
});

test('同一轮不重复写入；不同轮次正常各写一次', async t => {
  const text = '甲群约定周六爬山';
  const h = rig(t, {
    allowGroup: true,
    answer: () => ({ facts: [candidate(text, text)] }),
  });
  await h.channelTurn({ text, threadKey: GROUP_A, messageId: 'same-1' });
  await h.channelTurn({ text, threadKey: GROUP_A, messageId: 'same-1' });
  assert.equal(h.ingestCalls.length, 1);
  assert.equal(h.core.listFacts({ state: 'active', limit: 20 }).filter(row => row.text === text).length, 1);

  await h.channelTurn({ text: '第二句', threadKey: GROUP_A, messageId: 'same-2' });
  assert.equal(h.ingestCalls.length, 2);
});

test('bot-core 真实入站到 dialogue 的通道闭环：群聊读写接通且回复不阻塞', async t => {
  const text = '甲群约定周六爬山';
  const h = rig(t, {
    allowGroup: true,
    answer: () => ({ facts: [candidate(text, text)] }),
  });
  const adapter = new FakeBotPlatform({ platform: 'qq', botId: 'bot', baseMs: 5 });
  const core = new BotCore({
    log: h.log,
    dialogue: () => h.dialogue,
    gateway: () => undefined,
    path: () => undefined,
    identity: () => undefined,
    ledgerFile: join(h.root, 'outbox.json'),
    auditFile: join(h.root, 'rate-audit.jsonl'),
  });
  core.registerAdapter(adapter);
  await core.start();
  await adapter.emit({
    messageId: 'bot-msg-1',
    chatType: 'group',
    chatId: 'A',
    sender: { id: 'u1', name: '甲' },
    text,
  });
  assert.equal(adapter.sent.length, 1);
  assert.equal(adapter.sent[0].text, '好。');
  assert.equal(adapter.sent[0].threadKey, GROUP_A);
  await new Promise(resolve => setTimeout(resolve, 15));

  const rows = h.core.listFacts({ state: 'active', limit: 20 });
  const row = rows.find(item => item.text === text);
  assert.equal(row?.scope, 'group');
  assert.equal(row?.scopeGroup, 'A');

  // 第二轮同群消息读回刚写入的本群事实（回复仍不被 intake 阻塞）。
  await adapter.emit({
    messageId: 'bot-msg-2',
    chatType: 'group',
    chatId: 'A',
    sender: { id: 'u1', name: '甲' },
    text: '甲群约定周六爬山',
  });
  assert.equal(adapter.sent.length, 2);
  const messages = h.gatewayRequests.at(-1);
  assert.ok(messages.some(message => message.role === 'system' && message.content.includes(text)),
    JSON.stringify(messages.map(message => message.content)));
  await core.stop();
});
