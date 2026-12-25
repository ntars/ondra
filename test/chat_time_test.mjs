import assert from 'node:assert/strict';
import test from 'node:test';
import { applyEvent, initialState, renderReceipt, projectChatMessages, installChatProjection } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/chat-time.js';
import { completeConfig } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/settings.js';
import { timelineTextOf } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/types.js';

test('按投递顺序标记各自的接收时间，排队、取消、工具步骤和恢复均不改写时间', () => {
    let state = initialState();
    const event = (type, data, time) => { state = applyEvent(state, { type, data, time }); };
    const user = { role: 'user', source: { kind: 'user' } };
    const toolContext = { role: 'user', source: { kind: 'tool' } };
    const splice = (target, start, inserted, removedCount, time, outcome) =>
        event('agent/inbox/spliced', { target, start, inserted, removedCount, outcome }, time);
    const yesterday = Date.parse('2026-12-08T08:00:00Z');
    const today = yesterday + 86400000;
    const iso = at => new Date(at).toISOString();
    const receipt = () => renderReceipt(state, iso);
    event('assistant/message', { message: { content: [{ type: 'text', text: '翻到哪儿了？' }] } }, yesterday);
    splice('next-turn', 0, [user], 0, today);
    splice('next-step', 0, [user], 0, today + 10);
    splice('next-step', 0, [], 1, today + 20, 'canceled');
    splice('next-step', 0, [toolContext, user], 0, today + 30);
    state = JSON.parse(JSON.stringify(state));
    event('turn/start', { turn: 2 }, today + 50);
    splice('next-step', 0, [], 2, today + 100);
    splice('next-turn', 0, [], 1, today + 100);
    const expected = [
        '第 2 轮的消息时间（按本批用户发言顺序）',
        '上次角色回复于 ' + iso(yesterday),
        '用户消息 1 收到于 ' + iso(today + 30),
        '用户消息 2 收到于 ' + iso(today),
    ].join('\n');
    assert.equal(receipt(), expected);
    event('step/start', {}, today + 200);
    event('turn/start', { turn: 3 }, today + 300);
    splice('next-step', 0, [toolContext], 0, today + 300);
    splice('next-step', 0, [], 1, today + 350);
    assert.equal(receipt(), expected);
});

test('剧情模式展示事件先后，保留用户写进剧情的时间', () => {
    assert.equal(completeConfig({}).timeMode, 'story');
    assert.equal(completeConfig({ 'time-mode': 'real' }).timeMode, 'real');
    const rows = [{ at: 100, event: '次日早晨一起看信', artifact: '信' }];
    assert.equal(timelineTextOf(rows), '- 次日早晨一起看信（信）');
    assert.equal(timelineTextOf(rows, () => '12-09 08:00'), '- 12-09 08:00 次日早晨一起看信（信）');
});

const joinSections = sections => sections.map(section => section.text).join('\n\n');
const receiptSection = Object.freeze({ name: 'ondra:message-times', text: '用户消息 1 收到于 2026-12-10 20:00:00 GMT+08:00' });
const otherSection = Object.freeze({ name: 'working-directory', text: '当前目录是 /test' });
const snapshot = sections => Object.freeze({
    role: 'user',
    source: Object.freeze({ kind: 'runtime-context', form: 'snapshot', sections: Object.freeze(sections) }),
    content: Object.freeze([Object.freeze({ type: 'text', text: joinSections(sections) })]),
});

test('只过滤有来源标记的时间段，混合段保留其他内容，用户原话不动', () => {
    const user = { role: 'user', source: { kind: 'user' }, content: [{ type: 'text', text: receiptSection.text }] };
    const model = { ...user, role: 'assistant', source: { kind: 'model' } };
    const mixed = snapshot([otherSection, receiptSection]);
    const onlyTime = snapshot([receiptSection]);
    const unknown = { ...onlyTime, content: [{ type: 'text', text: '不认识的格式' }] };
    const original = Object.freeze([user, onlyTime, mixed, model, unknown]);
    const request = projectChatMessages(original, joinSections);
    assert.deepEqual(request, [user, snapshot([otherSection]), model, unknown]);
    assert.strictEqual(request[0], user);
    assert.strictEqual(request[2], model);
    assert.strictEqual(request[3], unknown);
    assert.deepEqual(original[2], snapshot([otherSection, receiptSection]));
    assert.strictEqual(projectChatMessages(request, joinSections), request);
});

test('只改适配器出站请求，保留 prepared call，卸载后恢复', () => {
    const adapter = { adapterStream(request, prepared) { return [this, request, prepared]; } };
    const llm = Object.create(adapter);
    const remove = installChatProjection(llm, joinSections);
    const request = Object.freeze({ messages: Object.freeze([snapshot([receiptSection])]), sessionId: 'same-session' });
    const prepared = {};
    const [receiver, sent, route] = llm.adapterStream(request, prepared);
    assert.strictEqual(receiver, llm);
    assert.strictEqual(route, prepared);
    assert.deepEqual(sent, { messages: [], sessionId: request.sessionId });
    assert.equal(request.messages.length, 1);
    remove();
    assert.strictEqual(llm.adapterStream, adapter.adapterStream);
    assert.strictEqual(llm.adapterStream(request, prepared)[1], request);
});

test('一次提交的多条发言各自计时，取消仍按 SDK 消息移除，剧情请求不泄露时间', () => {
    const entry = (...times) => ({
        role: 'user', source: { kind: 'user' },
        content: times.map((at, index) => ({ type: 'text', text: String(index), ondraSentAt: at })),
    });
    const batch = entry(200, 450);
    batch.content.splice(1, 0, {type: 'image', attachment: 'ref'});
    const splice = (state, edits) => applyEvent(state, {
        type: 'agent/inbox/spliced', time: 500,
        data: { target: 'next-turn', start: 0, inserted: [], ...edits },
    });
    let state = splice(initialState(), { inserted: [entry(101, 102), batch, {role: 'user', source: {kind: 'user'}}] });
    state = splice(state, { removedCount: 1, outcome: 'canceled' });
    state = splice(state, { removedCount: 2 });
    assert.deepEqual(state.batch, [200, 450, 500]);
    assert.deepEqual(projectChatMessages([batch], joinSections)[0].content, [
        { type: 'text', text: '0' }, {type: 'image', attachment: 'ref'}, { type: 'text', text: '1' },
    ]);
    assert.equal(batch.content[0].ondraSentAt, 200);
});

test('连发分行只影响模型出站文本。现实时间保留回执，剧情时间移除回执，网关转发不重复分行', () => {
    const input = Object.freeze({
        role: 'user', source: { kind: 'user' },
        content: ['给我留一份', '不，还是两份', '谢谢'].map((text, i) =>
            Object.freeze({ type: 'text', text, ondraSentAt: 100 + i })),
    });
    const receipt = snapshot([receiptSection]);
    for (const join of [undefined, joinSections]) {
        const llm = { adapterStream: request => request.messages };
        const remove = installChatProjection(llm, join);
        const projected = llm.adapterStream({ messages: [input, receipt] });
        assert.equal(projected[0].content.map(b => b.text).join(''), '给我留一份\n不，还是两份\n谢谢');
        assert.ok(!JSON.stringify(projected).includes('ondraSentAt'));
        assert.equal(projected[1], join ? undefined : receipt);
        assert.equal(llm.adapterStream({ messages: projected }), projected);
        assert.equal(input.content[1].text, '不，还是两份');
        remove();
    }
});
