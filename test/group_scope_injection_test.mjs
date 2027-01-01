import assert from 'node:assert/strict';
import { test } from 'node:test';
import { DatabaseSync } from 'node:sqlite';
import { SqliteStore } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-store-sqlite/lib/port.js';
import { MemoryRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/repository.js';
import { completeConfig as memorySettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/settings.js';
import { RecallRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/service.js';
import { completeConfig as recallSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/settings.js';
import { Injection } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/service.js';
import { completeConfig as injectSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/settings.js';
import { windowScopeOf } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/scope.js';
import { threadKeyOf } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-bot-core/lib/event.js';
import { Dedupe } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-inject-dedupe/lib/service.js';
import { completeConfig as dedupeSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-inject-dedupe/lib/settings.js';

const NOW = Date.UTC(2026, 11, 7, 8, 0, 0);
const log = { info() {}, warn() {}, error() {}, debug() {} };

function rig(t) {
  const db = new DatabaseSync(':memory:');
  const store = new SqliteStore(db, ':memory:', ':memory:', {}, true);
  t.after(() => store.close());
  const core = new MemoryRepository(store, memorySettings({}), log, () => NOW, {});
  assert.deepEqual(core.ensure(), []);
  const recall = new RecallRepository(core, undefined, undefined, undefined, recallSettings({}), log, () => NOW, () => undefined);
  const pinned = [];
  const sources = new Proxy({
    audit: () => ({ available: true, pinned: () => pinned.map(id => ({ id })) }),
    core: () => core,
    recall: () => recall,
  }, { get: (target, key) => (key in target ? target[key] : () => undefined) });
  const injection = new Injection({ settings: injectSettings({}), log, sources, now: () => NOW });
  const add = (text, extra = {}) => core.addFact({
    text, category: 'event', kind: 'episode', salience: 80, by: 'model', ...extra,
  });
  return { core, recall, injection, pinned, add };
}

test('群窗口只回看本群 + 默认三档，私聊/桌面窗口排除全部群记忆', t => {
  const h = rig(t);
  const groupA = h.add('甲群约定周六爬山', { chatId: 'group:A' });
  const groupB = h.add('乙群约定周日看展', { chatId: 'group:B' });
  const priv = h.add('用户在私聊里说怕高', { chatId: 'private:u1' });
  const pub = h.add('公共图书馆周一闭馆', { scope: 'public' });
  const legacy = h.add('旧群记忆没有群号', { chatId: 'group:' });
  assert.equal(h.core.getFact(legacy.id).scope, 'group');
  assert.equal(h.core.getFact(legacy.id).scopeGroup, '');

  const render = (query, scope) => h.injection.render({
    query, at: NOW, ...(scope === undefined ? {} : { scope }),
  }).text;

  const inA = render('约定', 'group:A');
  assert.match(inA, /甲群约定周六爬山/);
  assert.doesNotMatch(inA, /乙群约定周日看展|旧群记忆没有群号/);

  const inB = render('约定', 'group:B');
  assert.match(inB, /乙群约定周日看展/);
  assert.doesNotMatch(inB, /甲群约定周六爬山|旧群记忆没有群号/);

  const plain = render('约定');
  assert.doesNotMatch(plain, /甲群约定周六爬山|乙群约定周日看展|旧群记忆没有群号/);

  const privateWindow = render('约定', 'private');
  assert.doesNotMatch(privateWindow, /甲群约定周六爬山|乙群约定周日看展|旧群记忆没有群号/);

  // D-11 刻意取舍：private/owner/public 在群窗口里仍可见（她记得的是「你」）。
  assert.match(render('怕高', 'group:A'), /用户在私聊里说怕高/);
  assert.match(render('图书馆', 'group:A'), /公共图书馆周一闭馆/);

  // 空/坏群 id 不能当万能 key：退回默认三档，一条群记忆都不给。
  for (const bad of ['group:', 'group:   ', 'group', 'bogus', 'group: A ']) {
    const text = render('约定', bad);
    if (bad === 'group: A ') {
      assert.match(text, /甲群约定周六爬山/);
      assert.doesNotMatch(text, /乙群约定周日看展/);
    } else {
      assert.doesNotMatch(text, /甲群约定周六爬山|乙群约定周日看展|旧群记忆没有群号/, `坏 scope=${bad} 漏出群记忆`);
    }
  }

  // 老数据没有 scopeGroup 时任何窗口都看不到（无法证明属于本群就不给）。
  for (const scope of [undefined, 'group:A', 'group:B']) {
    assert.doesNotMatch(render('旧群记忆', scope), /旧群记忆没有群号/);
  }
  assert.ok(groupA.id && groupB.id && priv.id && pub.id);
});

test('render 把窗口 scope 传给 recall.search，索引缓存键按 scope 分开', t => {
  const h = rig(t);
  h.add('甲群约定周六爬山', { chatId: 'group:A' });
  h.add('乙群约定周日看展', { chatId: 'group:B' });

  const seenScopes = [];
  const original = h.recall.search.bind(h.recall);
  h.recall.search = request => {
    seenScopes.push(request?.scope);
    return original(request);
  };

  h.injection.render({ query: '约定', scope: 'group:A', at: NOW });
  assert.equal(seenScopes.at(-1), 'group:A');
  assert.equal(h.recall.cache?.key, 'group:A');

  h.injection.render({ query: '约定', scope: 'group:B', at: NOW });
  assert.equal(seenScopes.at(-1), 'group:B');
  assert.equal(h.recall.cache?.key, 'group:B');

  h.injection.render({ query: '约定', at: NOW });
  assert.equal(seenScopes.at(-1), undefined);
  assert.equal(h.recall.cache?.key, 'default');

  // 去重路径也必须透传 scope，否则真实聊天里 scope 会静默丢掉。
  const renders = [];
  const dedupe = new Dedupe({
    settings: dedupeSettings({ enable: true }),
    log,
    sources: {
      inject: () => ({
        available: true,
        render: request => {
          renders.push(request);
          return { text: '', chars: 0, plan: { ids: [], digest: 'd', dropped: [], suppressed: [], overBudget: false } };
        },
      }),
      dialogue: () => undefined,
    },
    now: () => NOW,
  });
  dedupe.begin({ conversationId: 'conv-group', query: '约定', scope: 'group:A' });
  assert.equal(renders.at(-1)?.scope, 'group:A');
});

test('群窗口下被 scope 白名单隐藏的条目有计数与降级说明', t => {
  const h = rig(t);
  const groupA = h.add('甲群约定周六爬山', { chatId: 'group:A' });
  const groupB = h.add('乙群约定周日看展', { chatId: 'group:B' });
  h.pinned.push(groupA.id, groupB.id);

  const inA = h.injection.plan({ query: '', scope: 'group:A', at: NOW });
  assert.ok(inA.hidden.some(item => item.id === `mem:${groupB.id}`), JSON.stringify(inA.hidden));
  assert.ok(!inA.hidden.some(item => item.id === `mem:${groupA.id}`));
  assert.ok(inA.degradations.some(item => item.kind === 'scope-hidden' && item.note.includes('1')));

  const plain = h.injection.plan({ query: '', at: NOW });
  assert.equal(plain.hidden.length, 2);
  assert.ok(plain.degradations.some(item => item.kind === 'scope-hidden' && item.note.includes('2')));
  assert.ok(!plain.ids.includes(`mem:${groupA.id}`));
  assert.ok(!plain.ids.includes(`mem:${groupB.id}`));
});

test('会话元数据解析：bot-core threadKey / 宿主 session 元数据 / 冲突与空 id 安全降级', () => {
  assert.equal(windowScopeOf({
    threadKey: threadKeyOf({ platform: 'qq', botId: 'bot', chatType: 'group', chatId: '123', sender: { id: 'u1' } }),
  }), 'group:123');
  // 同一个群不同发送者是两个 threadKey，但群窗口 scope 必须相同（sender 不参与权限）。
  assert.equal(windowScopeOf({
    threadKey: threadKeyOf({ platform: 'qq', botId: 'bot', chatType: 'group', chatId: '123', sender: { id: 'u2' } }),
  }), 'group:123');
  assert.equal(windowScopeOf({
    threadKey: threadKeyOf({ platform: 'qq', botId: 'bot', chatType: 'private', chatId: 'u1' }),
  }), 'private');

  assert.equal(windowScopeOf({ chatType: 'group', chatId: 'A' }), 'group:A');
  assert.equal(windowScopeOf({ session: { metadata: { chatType: 'group', chatId: 'B' } } }), 'group:B');
  assert.equal(windowScopeOf({ agent: { session: { groupId: 'C' } } }), 'group:C');
  assert.equal(windowScopeOf({ scope: 'group:D' }), 'group:D');
  assert.equal(windowScopeOf({ chatId: 'group:E' }), 'group:E');

  // 空/坏群 id 降级为默认三档，不拿 sender 顶包。
  assert.equal(windowScopeOf({ chatType: 'group' }), undefined);
  assert.equal(windowScopeOf({ chatType: 'group', chatId: '' }), undefined);
  assert.equal(windowScopeOf({ chatType: 'group', chatId: '   ', sender: { id: 'u1' } }), undefined);
  assert.equal(windowScopeOf({ scope: 'group:' }), undefined);
  assert.equal(windowScopeOf({ groupId: '   ' }), undefined);
  assert.equal(windowScopeOf({ sender: { id: 'u1' } }), undefined);

  // 冲突元数据宁可退回默认三档，也不能把群记忆带进私聊。
  assert.equal(windowScopeOf({ chatType: 'private', scope: 'group:A' }), undefined);
  assert.equal(windowScopeOf({ chatType: 'group', chatId: 'A', scope: 'group:B' }), undefined);

  // 私聊与桌面默认面：不拉任何群记忆。
  assert.equal(windowScopeOf({}), undefined);
  assert.equal(windowScopeOf({ chatType: 'private', chatId: 'u1' }), 'private');
});
