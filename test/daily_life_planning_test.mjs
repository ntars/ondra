import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { test } from 'node:test';
import { apply as clock } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-clock/lib/index.js';
import { apply as rhythm } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-life-rhythm/lib/index.js';
import { apply as dailyLife } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-daily-life/lib/index.js';
import { lifeCandidates, lifeSharePrompt, parseLifeShare } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-proactive-reason/lib/life-share.js';

const rule = (title, start, end, extra) => ({ scope: 'daily', title, start, end, place: '北营', ...extra });
const role = 'general';
const kernel = '北境守将，在军营中修补旧地图。';
const world = '北营到山口相距十里。';

// 使用实际时钟换算、兴趣抽取、日程推进和提示组装。只替换计时器和模型。
function setup(t, answer) {
    const root = mkdtempSync(join(tmpdir(), 'ondra-life-schedule-'));
    t.after(() => rmSync(root, { recursive: true, force: true }));
    let at = Date.parse('2026-12-17T08:00:00+08:00');
    let current = role;
    t.mock.method(Date, 'now', () => at);
    const calls = [], sections = [], services = new Map();
    const ctx = {
        logger: () => ({ info() {}, warn: assert.fail }),
        get: key => services.get(key),
        provide: (key, value) => services.set(key, value),
        effect: fn => fn(),
        inject: (keys, fn) => { if (keys.every(key => services.has(key))) fn(ctx); },
    };
    ctx.provide('ondra-path-layout', { fileIn: (dir, name) => join(root, dir, name),
        prepareFile: file => mkdirSync(dirname(file), { recursive: true }) });
    ctx.provide('ondra-persona-core', { stats: () => ({ personaId: current }),
        compose: () => ({ personaId: current, sections: [{ id: 'kernel', text: current === role ? kernel : '' }] }) });
    ctx.provide('ondra-worldbook', { constantBlock: () => ({ text: world }) });
    ctx.provide('systemPrompt', { section: section => sections.push(section) });
    ctx.provide('magpie', { available: true, complete: async request => {
        const [system, task] = request.messages;
        const input = JSON.parse(task.content.split('\n').at(-1));
        calls.push({ input, system: system.content, task: task.content });
        return { text: JSON.stringify(await answer(input)) };
    } });
    clock(ctx, { timeZone: 'Asia/Shanghai' });
    ctx.provide('ondra-clock', { ...ctx.get('ondra-clock'), every() {}, after() {} });
    rhythm(ctx, { exploreRate: 1 });
    const open = () => {
        dailyLife(ctx);
        return ctx.get('ondra-daily-life');
    };
    const move = (minute, day = 0) => {
        at = Date.parse('2026-12-17T00:00:00+08:00') + (minute + day * 1440) * 60000;
    };
    return { open, move, calls, ctx, rhythm: ctx.get('ondra-life-rhythm'),
        switchTo: id => { current = id; }, chat: () => sections.at(-1).text({ agent: {} }) };
}

test('当天规划按人设补空，兴趣探索、路程、休息、重启和手动课表共用一张表', async t => {
    const choice = { title: '试刻木印', place: '西帐', tag: 'create', minutes: 25 };
    const f = setup(t, () => ({
        items: [
            rule('撞上点兵', '08:30', '09:00'),
            rule('校勘旧图', '13:00', '14:00', { scene: '图角摊开，露出一条很淡的墨线' }),
            rule('闯入休息时段', '23:20', '23:55'),
        ],
        interests: [choice, choice, { ...choice, title: '不合规', minutes: -1 },
            { ...choice, title: '听夜风', start: '18:00', end: '22:30' }],
    }));
    let life = f.open();
    life.save(role, { revision: 0, enable: true, rules: [
        rule('点兵', '08:30', '09:00', { needsResult: true }), rule('巡防', '14:30', '18:00'),
    ] });
    for (let minute = 480; minute <= 1380; minute += 5) {
        f.move(minute);
        if (minute === 690) life = f.open();
        await life.tick(role);
        const view = life.view(role);
        assert.ok(view.items.filter(i => i.status === 'active').length <= 1);
        if (minute < 780) assert.equal(view.experiences.length, 0);
    }
    assert.equal(f.calls.length, 1);
    assert.ok(f.calls[0].system.includes(kernel) && f.calls[0].system.includes(world));
    assert.deepEqual(f.calls[0].input.interests, []);
    assert.equal(f.rhythm.stats().activities, 0);
    const { items, experiences } = life.view(role);
    assert.deepEqual(items.map(i => i.title), ['点兵', '试刻木印', '校勘旧图', '巡防', '听夜风']);
    assert.equal(items[0].status, 'awaiting-result');
    assert.ok(items[1].startMinute >= 560 && items[1].endMinute <= 760);
    assert.ok(items[4].startMinute >= 1100 && items[4].endMinute <= 1350);
    assert.equal(experiences.length, 1);
    assert.match(experiences[0].text, /墨线/u);
    assert.deepEqual(life.record(role).interestHistory.map(i => i.times), [1, 1]);
    f.move(480, 1);
    await life.tick(role);
    assert.deepEqual(f.calls[1].input.interests, ['听夜风', '试刻木印']);
    life.setAutoSupplement(role, { revision: life.view(role).revision, enabled: false });
    for (let minute = 485; minute < 1380; minute += 5) {
        f.move(minute, 1);
        await life.tick(role);
    }
    assert.deepEqual(life.view(role).items.map(i => i.title), ['点兵', '校勘旧图', '巡防']);
    assert.equal(f.calls.length, 2);
});

test('没有角色资料或规划途中换人时不拿旧兴趣兜底，手动生活仍能运行', async t => {
    let finish;
    const f = setup(t, () => new Promise(resolve => { finish = resolve; }));
    const life = f.open();
    life.save(role, { revision: 0, enable: true, rules: [] });
    const pending = life.tick(role);
    f.switchTo('unconfigured');
    finish({ items: [rule('不应生效', '09:00', '10:00')],
        interests: [{ title: '试刻木印', place: '北营', tag: 'create', minutes: 30 }] });
    await pending;
    life.save('unconfigured', { revision: 0, enable: true, rules: [rule('听风', '08:00', '08:20')] });
    for (let m = 480; m <= 675; m += 5) {
        f.move(m);
        await life.tick('unconfigured');
    }
    assert.equal(f.calls.length, 1);
    assert.equal(life.view('unconfigured').items[0].status, 'completed');
    assert.equal(life.view('unconfigured').items.length, 1);
    f.switchTo(role);
    await life.tick(role);
    assert.deepEqual(life.view(role).items, []);
    assert.deepEqual(life.shareNotes(role, Date.now()), []);
});

test('经历跨天接续只认本次提供的编号，未发生的细节、旧回执和现实时间不进剧情', async t => {
    const goal = '认清旧图上的水道';
    const f = setup(t, input => {
        switch (input.date) {
            case '2026-12-17': return { items: [
                { forItem: input.items[0].id, scene: '图角有未干的泥点', goal, result: '不能提前写结果' },
                { forItem: input.items[1].id, title: '错地方', scene: '不能贴错场景' },
                rule('错过的安排', '17:00', '18:00', { scene: '未曾看见的水鸟' }),
            ] };
            case '2026-12-18': return { items: [
                rule('无来源', '08:10', '08:20', { continues: 'P99' }),
                rule('到驿站核实支流', '10:00', '10:30', { continues: input.progress[0].id,
                    goal: '模型擅改的目标', scene: '驿簿夹着一片树叶', status: 'completed', result: '猜测' }),
                rule('同一次进展不排两遍', '13:00', '14:00', { continues: input.progress[0].id }),
            ] };
            default: return { items: [] };
        }
    });
    f.ctx.provide('ondra-prompt-inject', { settings: { timeMode: 'story' } });
    let life = f.open();
    const initial = life.save(role, { revision: 0, enable: true, rules: [
        rule('核对舆图', '08:10', '08:20', { needsResult: true }), rule('点兵', '09:00', '09:30'),
    ] });
    await life.tick(role);
    assert.deepEqual(f.calls[0].input.free, ['09:50–23:30']);
    assert.equal(life.shareNotes(role, Date.now()).length, 0);
    assert.doesNotMatch(f.chat(), /泥点|写结果|错场景|水鸟|2026-12|08:10/u);
    life.save(role, { revision: initial.revision, rules: initial.rules });
    for (const m of [490, 495, 500]) { f.move(m); await life.tick(role); }
    const first = life.view(role).items[0];
    assert.equal(first.status, 'awaiting-result');
    assert.equal(first.goal, goal);
    assert.equal(life.view(role).rules[0].goal, undefined);
    const [scene] = life.shareNotes(role, Date.now());
    assert.equal(scene.text, '图角有未干的泥点');
    life.recordDisclosure(role, scene.id, { id: 'secret-receipt', at: Date.now(), text: '另一条内容' });
    assert.deepEqual(life.shareNotes(role, Date.now()), []);
    f.move(480, 1);
    life = f.open();
    assert.match(f.chat(), /图角有未干的泥点/u);
    await life.tick(role);
    const input = f.calls[1].input;
    assert.equal(input.progress.length, 1);
    assert.equal(input.progress[0].status, 'awaiting-result');
    assert.equal(input.progress[0].scene, scene.text);
    assert.doesNotMatch(JSON.stringify(input), /水鸟|secret-receipt|另一条内容|evidence|disclosures/u);
    assert.doesNotMatch(f.chat(), /树叶|2026-12|08:10|secret-receipt|另一条内容|猜测/u);
    assert.match(life.context(role), /2026-12-18/u);
    assert.deepEqual(life.shareNotes(role, Date.now()), []);
    const added = life.view(role).items.filter(item => item.source === 'model');
    assert.equal(added.length, 1);
    assert.equal(added[0].continues, first.id);
    assert.equal(added[0].goal, goal);
    assert.equal(added[0].status, 'planned');
    const context = JSON.parse(life.context(role, true));
    assert.equal(context.items.find(item => item.title === added[0].title).continues, context.recent[0].id);
    for (let m = 600; m <= 630; m += 5) { f.move(m, 1); await life.tick(role); }
    assert.deepEqual(life.shareNotes(role, Date.now()).map(item => item.text), ['驿簿夹着一片树叶']);
    f.move(480, 2);
    await life.tick(role);
    const [progress] = f.calls[2].input.progress;
    assert.equal(progress.title, '到驿站核实支流');
    assert.equal(progress.previous.status, 'awaiting-result');
    assert.equal(progress.goal, goal);
    const previous = JSON.parse(life.context(role, true)).recent[0].previous;
    assert.ok(previous.id && !previous.id.includes('2026'));
    assert.equal(life.week(role).days.find(d => d.date === '2026-12-17').items[0].canReportResult, true);
    const inputResult = { resultFor: previous.id, success: true, text: '支流确实向北' };
    const evidence = { id: 'result-one', source: 'role-decision', sessionId: 'private-key', messageSeq: 33 };
    const report = life.change(role, inputResult, evidence);
    assert.equal(report.previousResult.id, first.id);
    assert.equal(report.previousResult.resultAt, Date.now());
    assert.equal(report.experiences[0].itemId, first.id);
    assert.equal(report.items[0].status, 'planned');
    assert.equal(life.view(role, '2026-12-17').items[0].result, inputResult.text);
    assert.equal(life.view(role, '2026-12-17').experiences.length, 1);
    assert.throws(() => life.change(role, { ...inputResult, success: false }, { id: 'second' }), /已有结果/u);
    assert.throws(() => life.change(role, { ...inputResult, resultFor: 'P1' }, { id: 'stale' }), /未执行/u);
    assert.doesNotMatch(f.chat(), /private-key|messageSeq|evidence|secret-receipt/u);
    f.move(480, 3);
    await life.tick(role);
    assert.match(JSON.stringify(f.calls[3].input.progress), /支流确实向北/u);
    assert.doesNotMatch(JSON.stringify(f.calls[3].input), /private-key|messageSeq|evidence|secret-receipt/u);
    f.move(480, 10);
    await life.tick(role);
    assert.deepEqual(f.calls.at(-1).input.progress, []);
});

test('临时经历也能跨天，补充失败时保留原表且不重复计费', async t => {
    const f = setup(t, input => {
        if (input.date === '2026-12-17') return { items: [] };
        if (input.date === '2026-12-18') return { items: [
            rule('重看水痕', '09:30', '10:00', { continues: input.progress[0].id }),
        ] };
        throw new Error('incomplete output');
    });
    const life = f.open();
    life.save(role, { revision: 0, enable: true, rules: [rule('点兵', '08:00', '08:30')] });
    await life.tick(role);
    life.change(role, { text: '看到石壁上有一条旧水痕' }, {
        id: 'secret-session:turn:raw', source: 'role-decision', sessionId: 'secret-session', messageSeq: 8,
    });
    f.move(480, 1);
    await life.tick(role);
    assert.equal(f.calls[1].input.progress[0].title, '看到石壁上有一条旧水痕');
    assert.doesNotMatch(f.calls[1].task + f.chat(), /secret-session|messageSeq/u);
    assert.equal(life.view(role).items[1].title, '重看水痕');
    f.move(570, 1);
    await life.tick(role);
    f.move(480, 2);
    const warnings = [];
    life.log.warn = (...args) => warnings.push(args);
    await life.tick(role);
    assert.equal(warnings.length, 1);
    assert.equal(f.calls[2].input.progress.length, 1);
    assert.equal(f.calls[2].input.progress[0].previous.title, '看到石壁上有一条旧水痕');
    const next = f.open();
    for (let m = 485; m <= 600; m += 5) { f.move(m, 2); await next.tick(role); }
    assert.equal(f.calls.length, 3);
    assert.deepEqual(next.view(role).items.map(i => i.title), ['点兵']);
});

test('分享只给本批短编号和已发生的背景，投递回执仍指向原经历', async t => {
    const f = setup(t, () => ({ items: [
        rule('向驿骑打听山路', '08:15', '08:30', { scene: '驿骑正抖落靴上的泥', goal: '找到上山的路', needsResult: true }),
        rule('清点粮草', '16:00', '17:00', { scene: '远处钟响了' }),
    ] }));
    const daily = f.open(), clock = f.ctx.get('ondra-clock');
    daily.save(role, { revision: 0, enable: true, rules: [] });
    for (const m of [480, 495, 500, 505, 510]) { f.move(m); await daily.tick(role); }
    const id = 'secret-session:66:{"text":"private-evidence"}';
    daily.change(role, { text: '我决定改走西门' }, { id, source: 'role-decision', sessionId: 'private' });
    const now = Date.now();
    const notes = daily.shareNotes(role, now);
    const candidates = lifeCandidates(notes, { clock, now, reason: { cooling: () => false }, personaId: role });
    const story = lifeSharePrompt(clock, now, candidates, true);
    const real = lifeSharePrompt(clock, now, candidates);
    for (const request of [story, real]) {
        assert.doesNotMatch(request, /secret-session|private|远处钟响了|清点粮草|evidence|itemId/u);
        assert.match(request, /向驿骑打听山路.*awaiting-result.*找到上山的路/u);
    }
    assert.doesNotMatch(story, /2026-12|08:|minutesAgo/u);
    assert.match(real, /2026-12-17 08:30.*\n.*08:15","minutesAgo":15/u);
    const send = id => parseLifeShare(JSON.stringify({ action: 'send', id, segments: ['我决定改走西门'] }), candidates);
    assert.throws(() => send(id), /候选编号/u);
    const picked = send(JSON.parse(story.split('\n').at(-1)).find(n => n.text.includes('西门')).id);
    assert.equal(picked.selected.id, id);
    assert.equal(daily.shareNotes(role, now).length, 2);
    daily.recordDisclosure(role, picked.selected.id, { id: 'delivery', at: now, text: picked.text });
    assert.deepEqual(f.open().shareNotes(role, now).map(n => n.text), ['驿骑正抖落靴上的泥']);
});
