import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { apply as firstMeet } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-first-meet/lib/index.js';
import { apply as lexicon } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-lexicon/lib/index.js';
import { boundaryUnit, pack, relationUnit } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-persona-assemble/lib/sections.js';
import { RelationshipService, DEFAULT_CONFIG } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-relationship/lib/index.js';
import { watchDesktopTurns } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-dialogue/lib/desktop_turn.js';

function host(directory, meet = {}) {
    const sessions = new Map();
    const services = new Map();
    const listeners = new Map();
    const cleanups = [];
    const log = { info() {}, warn() {}, debug() {}, error() {} };
    let persona = 'first-role';
    let render;
    services.set('ondra-persona-loader', { active: () => ({ id: persona }) });
    services.set('ondra-path-layout', {
        fileIn: (_, name) => join(directory, name),
        prepareFile: path => path,
    });
    services.set('systemPrompt', { section: spec => { render = spec.text; } });
    const ctx = {
        get: key => services.get(key),
        provide: (key, value) => { services.set(key, value); },
        logger: () => log,
        inject: (_, callback) => callback(ctx),
        effect: fn => { const dispose = fn(); if (typeof dispose === 'function') cleanups.push(dispose); },
        on: (type, callback) => { listeners.set(type, callback); },
    };
    services.set('ondra-relationship', new RelationshipService({ log, settings: DEFAULT_CONFIG, activePersona: () => persona }));
    firstMeet(ctx, meet);
    lexicon(ctx, {});
    watchDesktopTurns(ctx, log);
    return {
        get: ctx.get,
        switchTo: id => { persona = id; },
        close: () => cleanups.reverse().forEach(fn => fn()),
        begin(id, turn, messageId, text) {
            const agent = sessions.get(id) ?? { session: { id } };
            sessions.set(id, agent);
            listeners.get('agent/inbox/claimed')({ agent, turn, message: {
                id: messageId, role: 'user', source: { kind: 'user' },
                content: typeof text === 'string' ? [{ type: 'text', text }] : text,
            } });
            return render({ agent });
        },
        finish(id, turn, reason = 'completed') {
            const session = sessions.get(id).session;
            const emit = listeners.get('session/event');
            emit(session, { type: 'assistant/message', data: { turn, message: {
                role: 'assistant', source: { kind: 'model' }, content: [{ type: 'text', text: '回复' }],
            } } });
            emit(session, { type: 'turn/end', data: { turn, reason: { kind: reason } } });
        },
    };
}

test('default first turn respects an existing relationship and pauses old onboarding without deleting it', t => {
    const directory = mkdtempSync(join(tmpdir(), 'ondra-role-'));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    let runtime = host(directory);
    const first = runtime.begin('local', 1, 'new', '我们结婚已经十年啦。');
    assert.match(first, /本地互动记录尚少/);
    assert.match(first, /只补充角色 Skill.*倾诉时.*想找办法/);
    assert.doesNotMatch(first, /我们结婚已经十年啦/);
    assert.doesNotMatch(first, /不许先要名字|刚认识|不急于交底|还在了解|私人话题|朋友/);
    runtime.finish('local', 1);
    assert.equal(runtime.get('ondra-first-meet').snapshot().position, 0);
    assert.equal(runtime.get('ondra-relationship').read().interactions, 1);
    runtime.close();
    runtime = host(directory, { autoStart: true });
    const onboarding = runtime.begin('local', 2, 'second', '还记得我们上次去哪儿了吗？');
    assert.match(onboarding, /不许先要名字/);
    assert.doesNotMatch(onboarding, /【接话参考】|【只用于回答往事】/);
    runtime.finish('local', 2);
    runtime.close();
    runtime = host(directory);
    assert.equal(runtime.get('ondra-first-meet').plan().current, null);
    assert.equal(runtime.get('ondra-first-meet').snapshot().position, 1);
    runtime.close();
    runtime = host(directory, { autoStart: true });
    assert.ok(runtime.get('ondra-first-meet').plan().current);
    assert.equal(runtime.get('ondra-first-meet').snapshot().position, 1);
    runtime.close();
});

test('desktop completion belongs to the role at admission and stays idempotent across restart', t => {
    const directory = mkdtempSync(join(tmpdir(), 'ondra-role-'));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    let runtime = host(directory, { 'auto-start': true });
    const first = 'A';
    const second = 'B';
    const text = '两个角色收到相同的样本文字。';
    const prompt = runtime.begin(first, 1, 'same-id', text);
    assert.match(prompt, /不许先要名字/);
    assert.match(prompt, /相处分寸/);
    runtime.switchTo('second-role');
    assert.match(runtime.begin(second, 1, 'same-id', text), /不许先要名字/);
    runtime.finish(second, 1, 'aborted');
    assert.equal(runtime.get('ondra-lexicon').stats().samples, 0);
    assert.equal(runtime.get('ondra-first-meet').snapshot().position, 0);
    runtime.finish(first, 1);
    const relationship = runtime.get('ondra-relationship');
    assert.equal(relationship.read().interactions, 0);
    assert.equal(relationship.read().knownDays, 0, '取消回复不记活跃日');
    assert.equal(relationship.read('owner:first-role').interactions, 1);
    assert.equal(relationship.read('owner:first-role').knownDays, 1, '完成的来回记在收件角色名下');
    runtime.finish(first, 1);
    assert.equal(relationship.read('owner:first-role').interactions, 1);
    assert.equal(runtime.get('ondra-first-meet').snapshot().position, 0);
    assert.equal(runtime.get('ondra-lexicon').forPersona('first-role').stats().samples, 1);
    const imageTurn = runtime.begin(second, 2, 'image', [{ type: 'image', data: 'fixture' }]);
    assert.match(imageTurn, /相处分寸/);
    assert.match(imageTurn, /图里看得清/);
    assert.doesNotMatch(imageTurn, /不许先要名字|倾诉时|用户近期的表达习惯/);
    runtime.finish(second, 2);
    assert.equal(relationship.read().interactions, 1);
    assert.equal(relationship.read().segmentUnits, 8, '图片按一次简短分享计量，大小不参与');
    assert.equal(relationship.read().knownDays, 1, '单独分享图片也算当天交流');
    assert.equal(runtime.get('ondra-lexicon').stats().samples, 0);
    assert.equal(runtime.get('ondra-first-meet').snapshot().position, 0);
    runtime.begin(second, 3, 'retry-id', text);
    runtime.begin(second, 3, 'additional', '补充一句，嗯…？？🙂  ');
    runtime.finish(second, 3);
    assert.equal(relationship.read().interactions, 2);
    assert.equal(relationship.read().segmentUnits, 8 + text.length - 1 + 6, '同批文字和表情相加，空格、标点和角色回复不计');
    assert.equal(relationship.read('owner:first-role').segmentUnits, text.length - 1);
    runtime.close();
    runtime = host(directory, { 'auto-start': true });
    assert.equal(runtime.get('ondra-first-meet').snapshot().position, 1);
    assert.doesNotMatch(runtime.begin(first, 1, 'same-id', text), /不许先要名字/);
    runtime.finish(first, 1);
    assert.equal(runtime.get('ondra-lexicon').stats().samples, 1);
    runtime.begin(first, 2, 'different-message', text);
    runtime.finish(first, 2);
    assert.equal(runtime.get('ondra-lexicon').stats().samples, 2);
    assert.equal(runtime.get('ondra-first-meet').snapshot().position, 2);
    for (let turn = 3; turn <= 5; turn++) {
        runtime.begin(first, turn, 'distinct-' + turn, text);
        runtime.finish(first, turn);
    }
    assert.equal(runtime.get('ondra-first-meet').snapshot().done, true);
    runtime.switchTo('second-role');
    assert.equal(runtime.get('ondra-first-meet').snapshot().position, 1);
    assert.equal(runtime.get('ondra-lexicon').stats().samples, 2, 'both texts retained for a single exchange');
    runtime.close();
});

test('desktop rhythm uses only this role’s completed samples and keeps the Skill’s voice', t => {
    const directory = mkdtempSync(join(tmpdir(), 'ondra-role-'));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const runtime = host(directory);
    t.after(() => runtime.close());
    const lexicon = runtime.get('ondra-lexicon');
    const samples = Array.from({ length: 29 }, (_, i) => ({
        from: 'user', owner: true, text: `第${i}趟车到啦`, messageId: String(i), at: Date.now(),
    }));
    assert.equal(lexicon.observe(samples).accepted, 29);
    const before = runtime.begin('A', 1, 'before', '我到家啦');
    assert.match(before, /短气泡/);
    assert.doesNotMatch(before, /用户近期的表达习惯/);
    runtime.finish('A', 1);
    const learned = runtime.begin('A', 2, 'after', '我上次在路上遇见的是谁来着');
    assert.match(learned, /用户近期的表达习惯.*措辞沿用角色设定/);
    assert.match(learned, /【接话参考】/);
    assert.match(learned, /【只用于回答往事】/);
    assert.doesNotMatch(learned, /短气泡|第28趟车|我上次在路上/);
    const batch = runtime.begin('A', 2, 'more', '后来呢？');
    assert.equal(batch, learned, '同轮追加追问不会重复插入提醒或改变角色语感');
    runtime.switchTo('other-role');
    const other = runtime.begin('B', 1, 'other', '我昨天路上捡到一只猫，接下来怎么办？');
    assert.match(other, /短气泡/);
    assert.doesNotMatch(other, /用户近期的表达习惯|【只用于回答往事】/);
});

test('an exhausted packing budget retains every persona boundary', () => {
    const rules = ['保留甲角色的第一条边界', '保留甲角色的第二条边界'];
    const units = [relationUnit('本轮容不下的关系说明'), ...rules.map((line, index) =>
        boundaryUnit(String(index), line, index, true))];
    const packed = pack(units, 1, false);
    assert.deepEqual(packed.kept.get('boundaries').map(unit => unit.text), rules);
    assert.deepEqual(packed.kept.get('relation'), []);
});
