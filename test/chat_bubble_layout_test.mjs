import assert from 'node:assert/strict';
import test from 'node:test';
import { Rhythm } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-rhythm/lib/service.js';
import { completeConfig, normalizeUserLayer } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-rhythm/lib/settings.js';
import { desktopBubbles } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-proactive-reason/lib/desktop.js';
import { parseLifeShare } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-proactive-reason/lib/life-share.js';

function rhythm(config = {}) {
    return new Rhythm({
        settings: completeConfig(config), now: () => 0,
        clock: () => undefined, express: () => undefined, log: {},
    });
}

test('旧版和新版聊天节奏配置经过内核校验与配置分层后仍按同一组偏好分条', () => {
    const old = { 'max-messages': 4, 'chars-per-second': 8, 'reply-wait': 'patient' };
    const current = { maxMessages: 2, charsPerSecond: 12, replyWait: 'immediate' };
    const text = '甲\n乙\n丙\n丁';
    for (const [profile, count, speed, wait] of [
        [old, 4, 8, 'patient'],
        [{ ...old, ...current }, 2, 12, 'immediate'],
        [{ ...current, ...old }, 2, 12, 'immediate'],
    ]) {
        for (const config of [profile, normalizeUserLayer(profile)]) {
            const settings = completeConfig(config);
            assert.equal(settings.replyWait, wait);
            assert.equal(settings.charsPerSecond, speed);
            const parts = rhythm(config).chatBubbles(text);
            assert.equal(parts.length, count);
            assert.equal(parts.join(''), text);
        }
    }
});

test('a question stands alone while adjacent statements share a bubble and original spacing survives', () => {
    const planner = rhythm();
    assert.deepEqual(planner.chatBubbles('到啦。你在哪？'), ['到啦。', '你在哪？']);
    const text = '“到了！”\r\n  嗯？\n🍞在这。还有咖啡。  等等我。';
    const parts = planner.chatBubbles(text);
    assert.deepEqual(parts, ['“到了！”', '\r\n  嗯？', '\n🍞在这。还有咖啡。  等等我。']);
    assert.equal(parts.join(''), text);
    const lines = '甲\n乙\n丙\n丁\n戊';
    assert.deepEqual(planner.chatBubbles(lines), ['甲', '\n乙', '\n丙\n丁\n戊']);
    assert.deepEqual(rhythm({ maxMessages: 4 }).chatBubbles(lines), ['甲', '\n乙', '\n丙', '\n丁\n戊']);
    assert.deepEqual(rhythm({ maxMessages: 1 }).chatBubbles(lines), [lines]);
});

test('a slightly long sentence stays intact at the default pace without changing explicit caps or non-chat plans', () => {
    const first = '整理旧书的时候，从一本翻卷了边的词典里掉出来一张车票，背面居然还有我小时候画的鸭子。';
    const planner = rhythm();
    const text = first + '你看像吗？';
    assert.deepEqual(planner.chatBubbles(text), [first, '你看像吗？']);
    const plan = planner.plan({ text, chatLayout: true });
    assert.equal(plan.overflowCount, 1);
    assert.equal(plan.messages[0].overflow, true);
    assert.ok(planner.plan({ text: first }).messages.length > 1);
    const tight = rhythm({ maxCharsPerMessage: 25 }).chatBubbles(first);
    assert.ok(tight.length > 1);
    assert.equal(tight.join(''), first);
    assert.ok(tight.every(part => [...part].length <= 25));
});

test('single replies, disabled rhythm and fenced code keep their text', () => {
    assert.deepEqual(rhythm().chatBubbles('在呢'), ['在呢']);
    assert.deepEqual(rhythm({enable: false}).chatBubbles('好。走吧。'), ['好。走吧。']);
    const text = '可以这样写。\n```js\n  greet();\n```';
    assert.deepEqual(rhythm().chatBubbles(text), [text]);
});

test('ordinary replies and openings keep complete actions and quoted dialogue before counting bubbles', () => {
    const planner = rhythm({ maxCharsPerMessage: 12, maxMessages: 4 });
    const paired = '（翻遍整只书包，又拿起那本写着「是今天吗？还是明天？」的手账。\r\n  找到夹在里面的旧车票。🎫）「就这个。你看？」';
    const aside = '*挪开压着纸角的杯子，\n  把另一张票也放到桌上。*';
    const lines = ['等下。', paired, aside, '认出来了？'];
    const text = lines.join('\n');
    const parts = planner.chatBubbles(text);
    assert.equal(parts.join(''), text);
    assert.deepEqual(parts.map(p => p.trim()), lines);
    assert.deepEqual(desktopBubbles(text, planner), lines);
    assert.equal(planner.stats().messages, 4);
    assert.deepEqual(desktopBubbles('刚才，\n又翻了一遍。', planner), ['刚才，又翻了一遍。']);
    for (const [settings, count] of [[{enable: false}, 1], [{maxMessages: 1}, 1], [{maxMessages: 2}, 2], [{}, 3]]) {
        const selected = rhythm(settings);
        const ordinary = selected.chatBubbles(text);
        const proactive = desktopBubbles(text, selected);
        assert.equal(ordinary.length, count);
        assert.equal(ordinary.join(''), text);
        assert.deepEqual(proactive, ordinary.map(part => part.trim()));
        assert.equal(proactive.join('\n'), text);
    }
});

test('unmatched punctuation, formatting, lists and multiplication leave later line breaks alone', () => {
    for (const lines of [
        ['（等一下。', '你到了？', '我来了。'],
        ['**今晚**', '* 一份', '* 两份', '2*3*4'],
        ['2*3', '4*5', '\\*好呀', '\\*可以'],
    ]) {
        const text = lines.join('\n');
        const selected = rhythm({ maxMessages: 4 });
        assert.deepEqual(selected.chatBubbles(text).map(part => part.trim()), lines);
        assert.deepEqual(desktopBubbles(text, selected), lines);
    }
});

test('a multiline life share retains its selected event and the limit applies across segments', () => {
    const events = [{ id: 'private-id' }, { id: 'second-event' }];
    const send = (segments, id = 'e2') => parseLifeShare(JSON.stringify({ action: 'send', id, segments }), events);
    const action = '（把旧车票捡起来，\n  翻到背面。）';
    const dialogue = '「这是谁画的？」';
    const share = send([action, dialogue]);
    assert.equal(share.selected, events[1]);
    assert.deepEqual(desktopBubbles(share.text, rhythm()), [action, dialogue]);
    assert.throws(() => send([action], 'private-id'));
    assert.throws(() => send([action, '  ']));
    assert.throws(() => send([action, ...Array(7).fill(dialogue)]));
    assert.equal(parseLifeShare('{"action":"skip"}', events), null);
});
