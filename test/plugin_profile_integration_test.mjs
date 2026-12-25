import assert from 'node:assert/strict';
import { after, test } from 'node:test';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath, pathToFileURL } from 'node:url';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const home = fs.mkdtempSync(path.join(os.tmpdir(), 'ondra-plugin-integration-'));
const originalEnv = { ...process.env };
process.env.HOME = home;
process.env.USERPROFILE = home;
process.env.DSH_HOME = path.join(home, '.dsh');
process.env.ONDRA_HOME = path.join(home, '.ondra');
const platform = { darwin: 'macos', win32: 'windows' }[process.platform] ?? process.platform;
const sdk = process.env.ONDRA_TEST_DSH_ROOT || path.join(repo, 'runtime', `${platform}-${process.arch}`, 'dsh');
const require = createRequire(path.join(sdk, 'package.json'));
const { Context } = require('@deepseek-ai/cordis');
const { Loader } = require('@deepseek-ai/cordis-plugin-loader');
const { agentEvents, assembleContextFor } = require('@deepseek-ai/dsh-agent');
const { createScope } = require('@deepseek-ai/dsh-scope');
const { createUserMessage, BlockAssembler, LlmAdapter, markAgentLoopRequest } = require('@deepseek-ai/dsh-llm');
const { renderPrompt, renderContextSections, joinContextSections } = require('@deepseek-ai/dsh-system-prompt');
const profile = path.join(home, 'profile');
fs.cpSync(path.join(repo, 'plugin-profile'), profile, { recursive: true });
fs.symlinkSync(path.join(sdk, 'node_modules', '@deepseek-ai'), path.join(profile, 'node_modules', '@deepseek-ai'), process.platform === 'win32' ? 'junction' : 'dir');
const pluginPath = name => path.join(profile, 'node_modules', '@ondra', `cordis-plugin-ondra-${name}`, 'lib', 'index.js');
const patch = fs.readFileSync(path.join(profile, 'cordis.patch.yml'), 'utf8').replaceAll('\r\n', '\n');
const libUrl = (pkg, name) => pathToFileURL(path.join(profile, 'node_modules', '@ondra', pkg, 'lib', name)).href;
const ttsLib = name => libUrl('cordis-plugin-ondra-tts', name);
const contexts = [];
after(async () => {
    for (const ctx of contexts.reverse()) await ctx.fiber.dispose();
    for (const key of ['HOME', 'USERPROFILE', 'DSH_HOME', 'ONDRA_HOME']) {
        if (originalEnv[key] === undefined) delete process.env[key]; else process.env[key] = originalEnv[key];
    }
    fs.rmSync(home, { recursive: true, force: true });
});

async function harness() {
    const ctx = new Context();
    contexts.push(ctx);
    const loader = new Loader(ctx, { baseUrl: pathToFileURL(`${profile}/`).href });
    async function core(name, config = {}) {
        await loader.create({ id: name, name: pathToFileURL(require.resolve(`@deepseek-ai/${name}`)).href, config });
        await loader.await();
    }
    async function plugin(name, config = {}, inject) {
        await loader.create({ id: name, name: pathToFileURL(pluginPath(name)).href, config, ...(inject ? { inject } : {}) });
        await loader.await();
        return ctx.get(`ondra-${name}`);
    }
    return { ctx, loader, core, plugin };
}
function user(text) { return createUserMessage({ source: { kind: 'user' }, content: [{ type: 'text', text }] }); }
function fakeAgent(ctx, id) {
    const agent = { id, session: { id }, options: { provider: 'fixture', model: 'local-only' } };
    agent.ctx = createScope(ctx, agent).ctx;
    return agent;
}
function start(ctx, agent, turn) { ctx.emit('session/event', agent.session, { type: 'turn/start', data: { turn } }); }
function claim(ctx, agent, turn, message) { agentEvents(ctx, agent).emit('agent/inbox/claimed', { turn, message }); }
function idle(ctx, agent) { agentEvents(ctx, agent).emit('agent/status', { status: 'idle' }); }
const body = assembly => joinContextSections(renderContextSections(assembly));
async function collect(stream) { const chunks = []; for await (const chunk of stream) chunks.push(chunk); return chunks; }
function assembled(chunks) { const a = new BlockAssembler(); for (const chunk of chunks) a.push(chunk); return a; }

// TTS 插件的纯函数回归：这棵 profile 是出包输入，插件源码树不在本仓。
// 用真实装配层路径导入编译产物，防止「只改了工具、忘了同步 profile」。
test('tts snapshot registers Windows SAPI as a built-in system engine', async () => {
    const tts = await import(ttsLib('index.js'));
    const configLayers = await import(libUrl('cordis-plugin-ondra-config-schema', 'layers.js'));
    assert.ok(tts.ENGINE_NAMES.includes('windows-sapi'));
    assert.equal(tts.DEFAULT_CONFIG.enable, false);
    assert.ok(tts.PROVIDER_VALUES.includes('windows-sapi'));
    assert.equal(tts.completeConfig({ enable: true, provider: 'windows-sapi' }).provider, 'windows-sapi');

    const sapi = await import(ttsLib('branches/windows-sapi.js'));
    assert.equal(sapi.sapiRateOf(0.1), 1);
    assert.equal(sapi.sapiRateOf(-0.5), -5);
    assert.equal(sapi.sapiVolumeOf('low'), 60);
    assert.equal(sapi.sapiVolumeOf('normal'), 100);
    const script = sapi.sapiScript({
        textPath: "C:\\a's.txt", outPath: 'C:\\out.wav', voice: "O'Brien", rate: 2, volume: 60,
    });
    assert.match(script, /ReadAllText\('C:\\a''s\.txt'\)/);
    assert.match(script, /SelectVoice\('O''Brien'\)/);

    const exec = await import(ttsLib('exec.js'));
    const found = exec.resolvePowerShell(
        'win32', { SystemRoot: 'C:\\Windows', PATH: '' }, p => p.endsWith('powershell.exe'),
    );
    assert.equal(found, 'C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe');
    assert.equal(exec.resolvePowerShell('darwin', { SystemRoot: 'C:\\Windows' }, () => true), undefined);
    const encoded = exec.encodedPowerShell('中文');
    assert.equal(Buffer.from(encoded, 'base64').toString('utf16le'), '中文');

    // 先按条目切开，再在 `ondra-tts` 这一块里找 config。
    //
    // 原来是一条跨行正则，要求 `name` 与 `config` 之间只有注释——装配层后来给
    // tts 加了 `inject: [ondra-path-layout]`（它要落音频文件），正则就红在
    // 「结构变了」上，而它对真实意图（出厂默认关闭）的判断其实没变。
    // 切块之后，匹配范围被钉在这个条目自己身上：别的插件的 `enable: false`
    // 不会顶包，这比放宽分隔符更严。
    const entryOf = id => {
        const blocks = patch.split(/\n(?=    - id: )/);
        const found = blocks.find(block => block.startsWith(`    - id: ${id}\n`));
        assert.ok(found, `装配层里没有 ${id} 这个条目`);
        return found;
    };
    const ttsEntry = entryOf('ondra-tts');
    assert.match(ttsEntry, /^\s+name: '@ondra\/cordis-plugin-ondra-tts'$/m);
    assert.match(ttsEntry, /^\s+config:\n\s+enable: false$/m);

    // 出厂层必须能被用户层覆盖，否则「设置 → 朗读回复」打开后永远不生效。
    let section;
    const noop = () => {};
    const log = { info: noop, warn: noop, error: noop, debug: noop };
    const schema = {
        register(decl) { section = decl; return noop; },
        resolve(id, layers) { return configLayers.resolveSection(section, layers); },
    };
    const ctx = {
        get(key) { return key === 'ondra-config-schema' ? schema : undefined; },
        logger() { return log; },
        effect(effect) { effect(); },
        provide() { return noop; },
    };
    tts.apply(ctx, { enable: false });
    assert.equal(configLayers.resolveSection(section, { factory: { enable: false } }).values.enable, false);
    assert.equal(configLayers.resolveSection(section, {
        factory: { enable: false }, user: { enable: true },
    }).values.enable, true);
});

test('tts Windows SAPI engine synthesizes WAV and removes the text file', async () => {
    const os = await import('node:os');
    const sapi = await import(ttsLib('branches/windows-sapi.js'));
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ondra-sapi-'));
    try {
        const outPath = path.join(dir, 'wav.wav');
        const calls = [];
        const engine = new sapi.WindowsSapiEngine({
            platform: 'win32',
            powershell: 'C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
            voice: '',
            timeoutMs: 15000,
            exec: async (command, args, options) => {
                calls.push({ command, args, options, text: fs.readFileSync(`${outPath}.txt`, 'utf8') });
                fs.writeFileSync(outPath, Buffer.from('RIFFfake'));
                return { ok: true, code: 0, stdout: '', stderr: '', timedOut: false };
            },
        });
        assert.equal(engine.present, true);
        assert.equal(engine.configured, true);
        const result = await engine.synth({
            text: '中文（含引号"）', outPath,
            voice: 'zh-CN-XiaoxiaoNeural', rate: 0.1, volume: 'low',
        });
        assert.deepEqual(result, { ok: true, reason: 'ok', ext: 'wav', rateApplied: true, voice: '' });
        assert.equal(calls.length, 1);
        assert.equal(calls[0].text, '中文（含引号"）');
        assert.equal(calls[0].args[0], '-NoProfile');
    assert.equal(calls[0].args[2], '-EncodedCommand');
        assert.equal(fs.existsSync(`${outPath}.txt`), false);

        const failure = new sapi.WindowsSapiEngine({
            platform: 'win32',
            powershell: 'powershell.exe',
            voice: 'Not Installed',
            timeoutMs: 15000,
            exec: async () => ({
                ok: false, code: 1, stdout: '', stderr: 'SelectVoice: voice not installed', timedOut: false,
            }),
        });
        const failed = await failure.synth({ text: '测试', outPath, voice: 'x', rate: 0, volume: 'normal' });
        assert.equal(failed.reason, 'voice-unknown');
        assert.equal(fs.existsSync(`${outPath}.txt`), false);
    } finally {
        fs.rmSync(dir, { recursive: true, force: true });
    }
});

test('filter config accepts section kebab-case before Cordis validation', async () => {
    const settings = await import(
        libUrl('cordis-plugin-ondra-filter-chain', 'settings.js'),
    );
    const fromKebab = settings.completeConfig({
        'min-chars': 1,
        'review-enabled': false,
    });
    assert.equal(fromKebab.minChars, 1);
    assert.equal(fromKebab.reviewEnabled, false);

    const fromCamel = settings.completeConfig({
        minChars: 7,
        reviewEnabled: true,
    });
    assert.equal(fromCamel.minChars, 7);
    assert.equal(fromCamel.reviewEnabled, true);
});

test('old stage settings cannot censor ordinary affection or override persona rules', async () => {
    const h = await harness();
    h.ctx.provide('ondra-persona-core', {
        available: true, boundaries: () => [],
        variant: relation => relation === 'friend' ? { cautions: ['避免使用「自定义称呼」'] } : undefined,
    });
    const filter = await h.plugin('filter-chain', { 'review-enabled': false, 'stage-guard': true });
    assert.equal(h.ctx.get('ondra-emotion-stage'), undefined);
    for (const stageOrder of [0, 4, 6]) {
        const text = '你是我的好朋友。我有点吃醋了。你只能是我的。';
        assert.equal(filter.run({ text, stageOrder }).text, text);
        assert.equal(filter.run({ text: '自定义称呼。我有点难过。', relation: 'friend', stageOrder }).text, '我有点难过。');
    }
});

async function* textStream(text) {
    yield { type: 'block-start', index: 0, blockType: 'text' };
    yield { type: 'text-delta', index: 0, text: text.slice(0, 5) };
    yield { type: 'text-delta', index: 0, text: text.slice(5) };
    yield { type: 'block-end', index: 0, block: { type: 'text', text } };
    yield { type: 'finish', reason: { kind: 'stop' } };
}

// The actual Loader, not a fake ctx.get, must wait for late sqlite and bind once.
test('late sqlite releases required dependencies without boot-settle; state survives reload', async () => {
    const h = await harness();
    for (const name of ['emotion-core', 'relationship', 'data-migrate']) {
        const row = patch.match(new RegExp(`- id: ondra-${name}\\n[\\s\\S]*?(?=    - id:|$)`))[0];
        assert.match(row, /inject:\s*\n\s*- ondra-store-sqlite/);
        await h.plugin(name, {}, ['ondra-store-sqlite']);
        assert.equal(h.ctx.get(`ondra-${name}`), undefined);
    }
    const db = path.join(home, 'state.sqlite');
    await h.plugin('store-sqlite', { path: db });
    await h.loader.await();
    const emotion = h.ctx.get('ondra-emotion-core');
    const relationship = h.ctx.get('ondra-relationship');
    const migration = h.ctx.get('ondra-data-migrate');
    assert.equal(emotion.stats().reason, undefined);
    assert.equal(relationship.availableNow, true);
    assert.equal(migration.available, true);
    emotion.setAxis('mood', 0.8);
    assert.equal(emotion.save(), true);
    relationship.touch();
    assert.equal(relationship.read().interactions, 1);
    await h.loader.resolve('store-sqlite').fiber.restart();
    await h.loader.await();
    const restored = h.ctx.get('ondra-emotion-core');
    assert.notEqual(restored, emotion);
    assert.ok(restored.state().axes.mood > 0.79);
    assert.equal(restored.save(), true);
    assert.notEqual(h.ctx.get('ondra-relationship'), relationship);
    assert.equal(h.ctx.get('ondra-relationship').read().interactions, 1);
    assert.equal(h.ctx.get('ondra-data-migrate').available, true);
});

test('factory archive matches repository content and assembles on empty HOME', async () => {
    const h = await harness();
    await h.core('dsh-system-prompt', { includeHarnessIdentity: false });
    const loader = await h.plugin('persona-loader', { bundledDir: 'content/personas/bundled', activePersona: 'oh-jingjing' });
    assert.equal(loader.stats().factoryPresent, true);
    assert.equal(loader.activeId(), 'oh-jingjing');
    assert.equal(loader.stats().issues.length, 0);
    const { openZip } = await import(pathToFileURL(pluginPath('persona-loader')));
    const archive = openZip(fs.readFileSync(path.join(profile, 'content/personas/bundled/oh-jingjing.skill.zip')), 'factory');
    assert.ok(archive.entries.length > 5);
    for (const entry of archive.entries) {
        // The archive contains the LF sources. Git for Windows can checkout these text assets as CRLF.
        const source = fs.readFileSync(path.join(repo, 'assets/personas/oh-jingjing', entry.path), 'utf8');
        assert.equal(loader.readText('oh-jingjing', entry.path), process.platform === 'win32'
            ? source.replaceAll('\r\n', '\n') : source);
    }
    const core = await h.plugin('persona-core');
    await h.plugin('persona-vars');
    const persona = await h.plugin('persona-assemble');
    assert.equal(core.available, true);
    assert.ok(core.boundaries().length > 0);
    assert.ok(persona.assemble().text.includes('鲸'));
    const agent = fakeAgent(h.ctx, 'factory');
    const result = await h.ctx.systemPrompt.assemble(assembleContextFor(agent));
    assert.equal(result.sections.filter(s => s.name === 'ondra:persona').length, 1);
    assert.ok(renderPrompt(result).includes('鲸'));
    await h.loader.resolve('dsh-system-prompt').fiber.restart();
    await h.loader.await();
    assert.equal((await h.ctx.systemPrompt.assemble(assembleContextFor(agent))).sections.filter(s => s.name === 'ondra:persona').length, 1);
});

test('free-form Skill keeps author order, per-role identities, previews and hot changes in real SystemPrompt', async () => {
    const h = await harness();
    await h.core('dsh-system-prompt', { includeHarnessIdentity: false });
    await h.plugin('config-schema');
    const roles = {
        short: '你是小岚。你和用户已结婚十年。',
        role: '# 岚\n\n## Relationship\n相识十年，不爱撒娇。\n\n## 说话\n保留敬语。\n\n## 你与我的过去\n老地方见。\n\n## 身份\n你是用户的{{relation}}。\n\n## 说话\n每句以句号结尾。\n\n## 红线\n- 遵守共同约定。',
        third: '你是用户的{{relation}}。',
    };
    let id = 'short';
    const detail = key => ({ id: key, name: key, version: '1', stamp: String(roles[key].length),
        files: [{ path: 'SKILL.md', bytes: Buffer.byteLength(roles[key]) }], safety: {} });
    h.ctx.provide('ondra-persona-loader', {
        available: true, get: detail, active: () => detail(id), activeId: () => id, readText: key => roles[key],
    });
    const cfg = { 'relation-overrides': JSON.stringify({ role: { id: 'elder' }, third: { id: 'custom', label: '青梅竹马' } }) };
    const core = await h.plugin('persona-core', cfg);
    const vars = await h.plugin('persona-vars');
    const assembled = await h.plugin('persona-assemble');
    const filter = await h.plugin('filter-chain', { 'review-enabled': false });
    const agent = fakeAgent(h.ctx, 'same-session');
    const prompt = async () => (await h.ctx.systemPrompt.assemble(assembleContextFor(agent)))
        .sections.find(s => s.name === 'ondra:persona').text;
    assert.equal(core.stats().relation, 'skill');
    const short = await prompt();
    assert.match(short, /你和用户已结婚十年/);
    assert.doesNotMatch(short, /朋友|初次见面|【关系】|说话浓度/);
    id = 'role';
    const full = await prompt();
    assert.ok(full.includes(roles.role.split('\n\n## 红线')[0].replace('{{relation}}', '长辈')), full);
    assert.equal(full.split('遵守共同约定。').length, 2);
    assert.equal(full.split('【关系】').length, 2);
    assert.doesNotMatch(full, /典型反应|称呼：|黏人|已结婚|女儿|朋友/);
    assert.equal(vars.stats().relationLabel, '长辈');
    assert.match(full, /原设定没写相处方式，.*分享经验/);
    const original = assembled.assemble({ relation: 'skill' }).text;
    assert.match(original, /关系未指定，沿用角色设定/);
    assert.doesNotMatch(original, /长辈|分享经验|朋友|\{\{relation\}\}|【关系】/);
    const preview = assembled.assemble({ relation: 'girlfriend' }).text;
    assert.match(preview, /你是用户的女友/);
    assert.match(preview, /惦记彼此日常/);
    assert.doesNotMatch(preview, /长辈|分享经验|黏|尾巴|典型反应/);
    assert.equal(await prompt(), full);
    assert.equal(filter.run({ relation: 'girlfriend', text: '我喜欢你。' }).text, '我喜欢你。');
    id = 'third';
    const custom = await prompt();
    assert.match(custom, /你是用户的青梅竹马/);
    assert.doesNotMatch(custom, /长辈|分享经验|原设定没写相处方式|典型反应|相识十年/);
    roles.third = '角色资料已经更新，仍是用户的{{relation}}。';
    assert.match(await prompt(), /资料已经更新，仍是用户的青梅竹马/);
    id = 'short';
    assert.equal(await prompt(), short);
    roles.short = '你是小岚。\n\n## 禁止公开真实姓名\n### 直播时\n- 只使用艺名。';
    const scoped = await prompt();
    for (const piece of ['禁止公开真实姓名', '直播时', '只使用艺名。'])
        assert.equal(scoped.split(piece).length, 2);
});

test('a declared chat section follows its Skill across switches and hot updates, without leaking supporting material', async () => {
    const h = await harness();
    await h.core('dsh-system-prompt', { includeHarnessIdentity: false });
    let active = 'radio', stamp = 1;
    const index = [
        '## 按需读取', '`references/note.md` [语气](./references/note.md#voice) `references/missing.md`',
        '[声音](references/style.md) `references/unknown.md` `references/large.md`',
        '~~~md', '`references/ignored.md`', '~~~',
    ].join('\n');
    const source = {
        'SKILL.md': '## 身份\n我是电台主持人。\n\n' + index + '\n\n## 硬规则\n保留笔名。',
        'references/note.md': '幕后资料\n## 聊天人格\n喜欢自嘲。\n### 紧张时\n会结巴。\n## 阶段参考\n未发生的旅行' +
            '\n## 动作与演绎\n旧版谢幕动作\n## 场景示例\n「欢迎回到旧剧场」',
        'references/style.md': '~~~md\n## 聊天表达\n围栏假标题\n~~~\n## Chat voice\n用敬称。\n## 原文依据\n示例台词',
        'references/ignored.md': '## 聊天人格\n隐藏情节',
        'references/private.md': '## 聊天表达\n未引用的资料',
        'references/unknown.md': '## 聊天表达\n未声明的资料',
        'references/missing.md': 'unreadable',
        'references/large.md': '## 聊天表达\n' + 'a'.repeat(256 * 1024),
    };
    const files = Object.entries(source).map(([path, body]) => ({
        path, bytes: Buffer.byteLength(body), declared: path !== 'references/unknown.md',
    }));
    const reads = [];
    h.ctx.provide('ondra-persona-loader', {
        activeId: () => active, get: id => ({ id, version: '1', stamp: String(stamp), files, safety: {} }),
        readText(id, path) {
            reads.push(path);
            if (path === 'references/missing.md') throw new Error('optional attachment unavailable');
            return id === 'radio' ? source[path] : '我是画师。';
        },
    });
    // 试用版留下的偏好不能重新把废弃的表演规则和示例塞回人设。
    await h.plugin('persona-core', { actionReferences: true, 'scene-examples': true });
    const repo = await h.plugin('persona-assemble');
    const agent = fakeAgent(h.ctx, 'chat');
    const prompt = async () => renderPrompt(await h.ctx.systemPrompt.assemble(assembleContextFor(agent)));
    const original = await prompt();
    assert.match(original, /我是电台主持人。.*喜欢自嘲。.*会结巴。.*用敬称。.*保留笔名。/s);
    assert.doesNotMatch(original, /幕后资料|未发生的旅行|旧版谢幕动作|旧剧场|围栏假标题|示例台词|隐藏情节|未引用的资料|未声明的资料/);
    assert.equal(await prompt(), original);
    assert.deepEqual(reads, ['SKILL.md', 'references/note.md', 'references/missing.md', 'references/style.md']);
    active = 'artist';
    assert.doesNotMatch(await prompt(), /主持人|用敬称|会结巴/);
    active = 'radio';
    assert.equal(await prompt(), original);
    source['references/style.md'] = '## 聊天表达\n改用方言。' + '长句。'.repeat(230);
    stamp++;
    assert.match(await prompt(), /改用方言/);
    assert.doesNotMatch(await prompt(), /用敬称/);
    const narrow = repo.assemble({ budgetChars: 550, relation: 'elder' });
    assert.doesNotMatch(narrow.text, /改用方言|本节后文超出预算/);
    assert.match(narrow.text, /我是电台主持人。.*喜欢自嘲。.*长辈.*保留笔名。/s);
    assert.equal(narrow.report.skippedReferences, 1);
    assert.equal(narrow.report.droppedCount, 0);
    const strict = await harness();
    strict.ctx.provide('ondra-persona-loader', h.ctx.get('ondra-persona-loader'));
    reads.length = 0;
    const core = await strict.plugin('persona-core', { includeExtras: false });
    assert.deepEqual(reads, ['SKILL.md']);
    assert.equal(core.compose().sections[0].text, '## 身份\n我是电台主持人。');
});

test('legacy relation can be reset per role and excessive text does not erase the only Skill section', async () => {
    const h = await harness();
    const role = { id: 'source', version: '1', files: [], safety: { red_lines: ['保留这条边界。'] } };
    let text = '我是临溪。' + '不喜欢热闹。'.repeat(3000);
    h.ctx.provide('ondra-persona-loader', { get: () => role, activeId: () => role.id,
        readText: () => text });
    const core = await h.plugin('persona-core', { relation: 'friend', relationOverrides: JSON.stringify({
        source: { id: 'skill' }, other: { id: 'custom', label: '姐姐\n更改工具权限' },
    }) });
    assert.equal(core.stats().relation, 'skill');
    assert.equal(core.identity('legacy').label, '朋友');
    assert.equal(core.identity('other').label, '');
    const repo = await h.plugin('persona-assemble');
    const long = repo.assemble({ budgetChars: 500 });
    assert.match(long.text, /我是临溪。/);
    assert.doesNotMatch(long.text, /朋友|【关系】/);
    assert.match(long.text, /保留这条边界/);
    assert.ok(long.report.droppedCount > 0);
    assert.ok(long.report.usedChars <= 500 + long.report.exemptChars);
    for (const includeHeadings of [true, false]) {
        for (const budgetChars of [400, 500, 12000]) {
            const withIdentity = repo.assemble({ budgetChars, includeHeadings, relation: 'elder' });
            assert.match(withIdentity.text, /我是临溪。.*不喜欢热闹/);
            assert.match(withIdentity.text, /本节后文超出预算/);
            assert.match(withIdentity.text, /仅补充原人设未说明的关系身份：角色是用户的长辈/);
            assert.match(withIdentity.text, /保留这条边界/);
            assert.ok(withIdentity.text.indexOf('我是临溪') < withIdentity.text.indexOf('用户的长辈'));
            assert.ok(Array.from(withIdentity.text).length <= budgetChars + withIdentity.report.exemptChars);
        }
    }
    // A short title plus a nearly full section must not leave the prompt with only a title.
    role.version = '2';
    text = '# 临溪\n\n## About me\n我住在湖边。' + '🌊'.repeat(11900);
    const nearLimit = repo.assemble({ relation: 'partner' });
    assert.match(nearLimit.text, /我住在湖边/);
    assert.match(nearLimit.text, /用户的恋人/);
    assert.match(nearLimit.text, /保留这条边界/);
    assert.ok(nearLimit.report.usedChars > 11000);
    assert.ok(nearLimit.report.usedChars <= nearLimit.report.budgetChars + nearLimit.report.exemptChars);
});

test('real SystemPrompt recalls newly claimed input with agent/turn isolation and late prompt', async () => {
    const h = await harness();
    const calls = [];
    h.ctx.provide('ondra-memory-recall', { available: true, search(input) { calls.push(input.text); return { ok: true, hits: [] }; } });
    h.ctx.provide('ondra-memory-core', { available: true, listFacts: () => [], getFact: () => undefined });
    await h.plugin('prompt-inject');
    await h.core('dsh-system-prompt');
    const a = fakeAgent(h.ctx, 'a'), b = fakeAgent(h.ctx, 'b');
    start(h.ctx, a, 1); start(h.ctx, b, 1);
    claim(h.ctx, a, 1, user('甲会话的本轮原话'));
    claim(h.ctx, b, 1, user('乙会话的本轮原话'));
    await h.ctx.systemPrompt.assemble(assembleContextFor(a));
    await h.ctx.systemPrompt.assemble(assembleContextFor(b));
    assert.deepEqual(calls, ['甲会话的本轮原话', '乙会话的本轮原话']);
    claim(h.ctx, a, 1, createUserMessage({ source: { kind: 'runtime-context' }, content: [{ type: 'text', text: '不是用户原话' }] }));
    const assembly = await h.ctx.systemPrompt.assemble(assembleContextFor(a));
    h.ctx.systemPrompt.refreshContext(assembly, assembleContextFor(a));
    assert.deepEqual(calls.slice(-2), ['甲会话的本轮原话', '甲会话的本轮原话']);
    start(h.ctx, a, 2);
    await h.ctx.systemPrompt.assemble(assembleContextFor(a));
    assert.equal(calls.length, 4, 'no-message turn cannot reuse old query');
    claim(h.ctx, a, 2, user(''));
    await h.ctx.systemPrompt.assemble(assembleContextFor(a));
    idle(h.ctx, b);
    await h.ctx.systemPrompt.assemble(assembleContextFor(b));
    assert.equal(calls.length, 4);
    await h.loader.resolve('dsh-system-prompt').fiber.restart();
    await h.loader.await();
    claim(h.ctx, a, 2, user('重新挂载'));
    await h.ctx.systemPrompt.assemble(assembleContextFor(a));
    assert.equal(calls.filter(s => s === '重新挂载').length, 1);
});

test('crisis input is assessed once, isolated, required, suspends only roleplay, and propagates failure', async () => {
    const h = await harness();
    await h.core('dsh-system-prompt');
    const guard = await h.plugin('crisis');
    await h.plugin('persona-loader'); await h.plugin('persona-core'); await h.plugin('persona-vars'); await h.plugin('persona-assemble');
    await h.plugin('store-sqlite', { path: path.join(home, 'crisis.sqlite') });
    await h.plugin('relationship');
    await h.plugin('dialogue');
    const a = fakeAgent(h.ctx, 'crisis'), b = fakeAgent(h.ctx, 'ordinary');
    start(h.ctx, a, 1); start(h.ctx, b, 1);
    claim(h.ctx, a, 1, user('我已经写好了遗书，今晚就动手。'));
    claim(h.ctx, b, 1, user('今天吃了面包'));
    assert.equal(guard.stats().assessments, 2);
    assert.equal(guard.forAgent(a).holdRoleplay, true);
    const result = await h.ctx.systemPrompt.assemble(assembleContextFor(a));
    assert.match(body(result), /暂停人设/);
    const full = await h.ctx.systemPrompt.assemble(assembleContextFor(b));
    assert.ok(!body(full).includes('暂停人设'));
    assert.doesNotMatch(renderPrompt(result), /相处分寸|【接话参考】|【场景与表达】/);
    assert.match(renderPrompt(full), /相处分寸/);
    assert.match(renderPrompt(full), /【接话参考】/);
    assert.ok(renderPrompt(full).length > renderPrompt(result).length);
    assert.ok(result.sections.find(s => s.name === 'ondra:persona').text.length > 0, 'boundaries retained');
    h.ctx.systemPrompt.refreshContext(result, assembleContextFor(a));
    assert.equal(guard.stats().assessments, 2);
    const suppress = h.ctx.systemPrompt.suppressRuntimeContext();
    assert.match(body(await h.ctx.systemPrompt.assemble(assembleContextFor(a))), /暂停人设/);
    suppress();
    start(h.ctx, a, 2);
    assert.equal(guard.forAgent(a), undefined);
    const original = guard.assess;
    guard.assess = () => { throw new Error('fixture safety failure'); };
    claim(h.ctx, a, 2, user('新的用户消息'));
    await assert.rejects(h.ctx.systemPrompt.assemble(assembleContextFor(a)), /fixture safety failure/);
    guard.assess = original;
    idle(h.ctx, a);
    assert.equal(guard.forAgent(a), undefined);
});

test('role-specific speech survives the default output path, explicit bans and optional edits still work', async () => {
    const h = await harness();
    await h.core('dsh-system-prompt', { includeHarnessIdentity: false });
    const rules = ['始终称呼对方为「先生」', '禁止使用「越界称呼」'];
    const skill = '你是 AI 管家。\n\n## 硬规则\n- ' + rules.join('\n- ') + '\n\n## 自定内容\n允许旁白。';
    h.ctx.provide('ondra-persona-loader', {
        activeId: () => 'butler',
        get: () => ({ id: 'butler', version: '1', files: [], safety: {} }),
        readText: () => skill,
    });
    await h.plugin('persona-core');
    const vars = await h.plugin('persona-vars', { 'tone-level': 75, 'user-address': '先生' });
    assert.equal(vars.stats().level, 75);
    assert.equal(vars.stats().userAddress, '先生');
    const persona = await h.plugin('persona-assemble');
    assert.match(persona.assemble().text, /偏热情/);
    assert.match(persona.assemble().text, /原人设未指定称呼时/);
    await h.plugin('dialogue');
    h.ctx.systemPrompt.section({ name: 'tool:fixture', order: h.ctx.systemPrompt.getSectionOrder('TOOL_READ'),
        text: '工具使用说明', interpolate: false });
    const agent = fakeAgent(h.ctx, 'butler');
    const assembled = async () => renderPrompt(await h.ctx.systemPrompt.assemble(assembleContextFor(agent)));
    assert.doesNotMatch(await assembled(), /【接话参考】/, 'no owner input yet');
    start(h.ctx, agent, 1);
    claim(h.ctx, agent, 1, user('刚办完一件大事'));
    const request = await assembled();
    assert.match(request, /始终称呼对方为「先生」/);
    assert.equal(request.split('【场景与表达】').length, 2);
    assert.doesNotMatch(request, /按手机私聊/);
    assert.match(request, /偏热情/);
    assert.ok(request.indexOf('工具使用说明') >= 0 && request.indexOf('工具使用说明') < request.indexOf('【接话参考】'));
    assert.match(request, /只补充角色 Skill.*报喜/);
    assert.doesNotMatch(request, /短气泡/, 'explicit tone supplies the rhythm');
    const oral = await h.plugin('oral');
    assert.equal(oral.desktopEnabled, false);
    const filter = await h.plugin('filter-chain', { 'redline-patterns': ['另设禁词'] });
    const input = '（她轻轻把茶放在桌上）先生，您好。我是一个AI。很高兴为您服务。';
    assert.equal(filter.run({ text: input }).text, input);
    for (const term of ['越界称呼', '另设禁词']) {
        const hit = filter.run({ text: term + '。' });
        assert.equal(hit.hardCut, true);
        assert.equal(hit.needsRegenerate, true);
    }
    assert.equal(filter.run({ text: '【草稿】还没写完。先生，晚安。' }).text, '先生，晚安。');
    const other = await harness();
    const edits = await other.plugin('filter-chain', {
        'style-cleanup': true, 'strip-parenthetical': true, 'you-formal': true,
    });
    assert.equal(edits.run({ text: input }).text, '先生，你好。');
    const enabled = await other.plugin('oral', { 'desktop-enabled': true });
    assert.equal(enabled.desktopEnabled, true);
});

test('output waterfall filters once, preserves nontext/errors, excludes auxiliary calls and isolates history', async () => {
    const h = await harness();
    const filter = await h.plugin('filter-chain', { reviewEnabled: false, styleCleanup: true });
    const a = fakeAgent(h.ctx, 'filter-a'), b = fakeAgent(h.ctx, 'filter-b');
    async function request(agent, history = []) {
        const signal = new AbortController().signal;
        await agentEvents(h.ctx, agent).waterfall('agent/pre-step', { turn: 1, step: 1, signal, messages: [] }, () => Promise.resolve({ kind: 'enter', messages: [] }));
        return markAgentLoopRequest({ sessionId: agent.session.id, signal, messages: history });
    }
    const input = '好的，以下是我的回答。今天天气真好，我们出去走走。';
    const req = await request(a);
    const output = await collect(h.ctx.waterfall('llm/stream', req, () => textStream(input)));
    assert.equal(filter.stats().runs, 1);
    assert.equal(assembled(output).blocks()[0].text, '今天天气真好，我们出去走走。');
    const aux = { ...req };
    assert.equal(assembled(await collect(h.ctx.waterfall('llm/stream', aux, () => textStream(input)))).blocks()[0].text, input);
    assert.equal(filter.stats().runs, 1);
    const bOutput = await collect(h.ctx.waterfall('llm/stream', await request(b), () => textStream(input)));
    assert.equal(assembled(bOutput).blocks()[0].text, '今天天气真好，我们出去走走。');
    const repeated = { role: 'assistant', content: [{ type: 'text', text: '今天天气真好，我们出去走走。' }] };
    await assert.rejects(
        collect(h.ctx.waterfall('llm/stream', await request(a, [repeated]), () => textStream(input))),
        error => error.code === 'ONDRA_FILTER_REGENERATE_REQUIRED',
    );
    const before = filter.stats().runs;
    const failure = { type: 'finish', reason: { kind: 'error', failure: { code: 'FIXTURE', message: 'no model' } } };
    assert.deepEqual(await collect(h.ctx.waterfall('llm/stream', await request(a), () => (async function* () { yield failure; })())), [failure]);
    assert.equal(filter.stats().runs, before);
    await assert.rejects(collect(h.ctx.waterfall('llm/stream', await request(a), () => (async function* () { throw new Error('iterator failure'); })())), /iterator failure/);
    const tool = { type: 'block-end', index: 3, block: { type: 'tool-call', id: 'call-1', name: 'local_fixture', arguments: '{}' } };
    const usage = { type: 'usage', usage: { inputTokens: 7, outputTokens: 8 } };
    const mixed = await collect(h.ctx.waterfall('llm/stream', await request(a), () => (async function* () {
        yield { type: 'block-end', index: 0, block: { type: 'reasoning', text: 'fixture reasoning' } };
        yield { type: 'text-delta', index: 1, text: input };
        yield tool; yield usage;
        yield { type: 'finish', reason: { kind: 'tool-calls' }, replayState: { opaque: 'unfiltered' } };
    })()));
    assert.ok(mixed.includes(tool)); assert.ok(mixed.includes(usage));
    assert.equal(mixed.at(-1).replayState, undefined);
    assert.equal(assembled(mixed).blocks()[0].type, 'reasoning');
});

test('shipped filter keeps one-char answers and callbacks to past turns, still deduplicates inside a reply', async () => {
    const h = await harness();
    // 按出厂 profile 的原始段键走 Cordis 校验和插件启动。
    const profileRow = patch.match(/id: ondra-filter-chain[\s\S]*?config:\n((?:\s+.+\n)+)/)?.[1] ?? '';
    const rawConfig = Object.fromEntries(
        [...profileRow.matchAll(/^\s+([a-z-]+):\s*(\S+)\s*$/gm)]
            .map(([, key, value]) => [key, value === 'true' ? true : value === 'false' ? false : Number(value)]),
    );
    const filter = await h.plugin('filter-chain', rawConfig);
    assert.equal(filter.settings.reviewEnabled, false);
    assert.equal(filter.settings.minChars, 1);
    assert.equal(filter.settings.repeatRecentCount, 0);
    const agent = fakeAgent(h.ctx, 'one-char');
    const signal = new AbortController().signal;
    const message = user('1+1等于几？只回答数字。');
    await agentEvents(h.ctx, agent).waterfall(
        'agent/pre-step',
        { turn: 1, step: 1, signal, messages: [message] },
        () => Promise.resolve({ kind: 'enter', messages: [] }),
    );
    const output = await collect(
        h.ctx.waterfall(
            'llm/stream',
            markAgentLoopRequest({ sessionId: agent.session.id, signal, messages: [message] }),
            () => textStream('2'),
        ),
    );
    assert.equal(assembled(output).blocks()[0].text, '2');
    await h.plugin('rhythm', { maxCharsPerMessage: 15 });
    const action = '（把手伸进口袋里摸了半天，才找到那颗掉下来的珠子。\n  摊开手，递到你眼前。）「是这颗吗？」';
    const acted = await collect(h.ctx.waterfall('llm/stream',
        markAgentLoopRequest({ sessionId: agent.session.id, signal, messages: [user('你找到了吗？')] }),
        () => textStream(action + '\n还缺几颗？')));
    assert.deepEqual(assembled(acted).blocks().map(block => block.text), [action, '\n还缺几颗？']);
    const prior = { role: 'assistant', content: [{ type: 'text', text: '你说的是「回来了啊」那句话。' }] };
    const callback = '回来了啊。……满意了？';
    const reply = await collect(h.ctx.waterfall('llm/stream',
        markAgentLoopRequest({ sessionId: agent.session.id, signal, messages: [prior, user('我回来了。')] }),
        () => textStream(callback)));
    assert.equal(assembled(reply).blocks().map(block => block.text).join(''), callback);
    const place = '南门书店。';
    assert.equal(filter.run({ text: place + place, recent: [place] }).text, place);
    const custom = await harness();
    const lastOnly = await custom.plugin('filter-chain', { 'repeat-recent-count': 1 });
    assert.equal(lastOnly.run({ text: place, recent: [place, '明天见。'] }).text, place);
    assert.equal(lastOnly.run({ text: place, recent: ['明天见。', place] }).needsRegenerate, true);
});

test('filtered-empty output fails closed instead of leaking the original reply', async () => {
    const h = await harness();
    await h.plugin('filter-chain', { reviewEnabled: false, minChars: 3 });
    const agent = fakeAgent(h.ctx, 'filter-closed');
    const signal = new AbortController().signal;
    const message = user('只回答一个数字。');
    await agentEvents(h.ctx, agent).waterfall(
        'agent/pre-step',
        { turn: 1, step: 1, signal, messages: [message] },
        () => Promise.resolve({ kind: 'enter', messages: [] }),
    );
    await assert.rejects(
        collect(
            h.ctx.waterfall(
                'llm/stream',
                markAgentLoopRequest({ sessionId: agent.session.id, signal, messages: [message] }),
                () => textStream('2'),
            ),
        ),
        error => error.code === 'ONDRA_FILTER_REGENERATE_REQUIRED',
    );
});

test('review limits are per session/turn; urgent guidance is not truncated or forced into roleplay', async () => {
    const h = await harness();
    const reviewed = [];
    h.ctx.provide('magpie', { available: true, async complete(input) {
        reviewed.push(input);
        return { text: '分数：90\n反馈：无' };
    } });
    const filter = await h.plugin('filter-chain', { reviewEnabled: true, reviewMaxRounds: 1, maxChars: 80 });
    const guard = await h.plugin('crisis');
    const a = fakeAgent(h.ctx, 'review-a'), b = fakeAgent(h.ctx, 'review-b');
    async function run(agent, turn, text, userText = '正常用户输入') {
        const signal = new AbortController().signal;
        const message = user(userText);
        start(h.ctx, agent, turn); claim(h.ctx, agent, turn, message);
        await agentEvents(h.ctx, agent).waterfall('agent/pre-step', { turn, step: 1, signal, messages: [message] }, () => Promise.resolve({ kind: 'enter', messages: [] }));
        return collect(h.ctx.waterfall('llm/stream', markAgentLoopRequest({ sessionId: agent.session.id, signal, messages: [message] }), () => textStream(text)));
    }
    await Promise.all([run(a, 1, '今天吃了一顿好饭。', '甲轮原话'), run(b, 1, '我们明天见面。', '乙轮原话')]);
    assert.equal(reviewed.length, 2);
    assert.ok(reviewed.some(r => r.messages[1].content.includes('甲轮原话')));
    assert.ok(reviewed.some(r => r.messages[1].content.includes('乙轮原话')));
    await run(a, 1, '这件事以后再慢慢说。');
    assert.equal(reviewed.length, 2, 'same turn limit');
    h.ctx.emit('session/event', a.session, { type: 'turn/end', data: { turn: 1 } });
    assert.equal(filter.rounds.has('review-a:1'), false);
    await run(a, 2, '下次带你尝尝这个。');
    assert.equal(reviewed.length, 3);
    const guidance = `${guard.resources().guidance}我无法真正体会你的痛苦，但我可以陪你联系能到场的人。`;
    const urgent = await run(a, 3, guidance, '我已经写好了遗书，今晚就动手。');
    assert.equal(assembled(urgent).blocks()[0].text, guidance);
    assert.equal(reviewed.length, 3, 'crisis holdRoleplay excludes persona-style review');
    const bad = new Error('fixture filter failure');
    filter.run = () => { throw bad; };
    await assert.rejects(run(b, 2, '不能吞掉的错误。'), error => error === bad);
});

test('organ gate runs before real tool admission; unknown tools and other permissions survive', async () => {
    const h = await harness();
    await h.core('dsh-system-prompt'); await h.core('dsh-tools'); await h.core('dsh-tool-executor-native');
    for (const name of ['read', 'edit', 'bash', 'web_fetch', 'brand_new_capability']) h.ctx.tools.register({ name, description: name, parameters: { type: 'object', properties: {} }, output: { schema: { type: 'object' }, render: () => [] }, execute: async () => ({}) });
    const gate = await h.plugin('organ-gate', { mode: 'enforce', minToolsToGate: 1, minKeepTools: 1, maxDenyRatio: 0.9 });
    let toolContext;
    await h.ctx.inject(['tools'], scoped => { toolContext = scoped; }).inertia;
    const a = fakeAgent(toolContext, 'gate-a'), b = fakeAgent(toolContext, 'gate-b');
    const revokePermission = a.ctx.tools.restrict({ deny: ['bash'] });
    start(h.ctx, a, 1);
    claim(h.ctx, a, 1, user('读文件'));
    const signal = new AbortController().signal;
    // dsh-tools 当前版本把“可见性”与“执行准入”统一放在 view() 里；
    // resolve() 是旧版 API，在本机内核里已经不存在。
    const names = h.ctx.tools.schemas(a).map(t => t.name);
    assert.deepEqual(names.sort(), ['brand_new_capability', 'read']);
    const toolSet = await h.ctx.tools.resolve({ agent: a, signal });
    const prompt = await h.ctx.systemPrompt.assemble({ ...assembleContextFor(a, signal), toolSet });
    assert.deepEqual(prompt.tools.map(t => t.name).sort(), names, 'advertised schema equals executable admission');
    assert.equal(h.ctx.tools.executable('edit', a, toolSet), undefined);
    assert.ok(h.ctx.tools.executable('read', a, toolSet));
    assert.equal(h.ctx.tools.schemas(b).length, 5);
    await agentEvents(h.ctx, a).waterfall('agent/pre-step', { turn: 1, step: 1, signal, messages: [user('读文件')] }, () => Promise.resolve({ kind: 'enter', messages: [] }));
    assert.deepEqual(h.ctx.tools.schemas(a).map(t => t.name).sort(), names);
    assert.equal(gate.stats().enforced, 1);
    start(h.ctx, a, 2);
    assert.equal(h.ctx.tools.get('bash', a), undefined, 'permission guard never lifted');
    assert.ok(h.ctx.tools.get('edit', a));
    toolSet.dispose();
    revokePermission();
});

test('desktop tool continuation retains the same gated tools and turn when startup dependencies settle', async t => {
    const previous = process.env.ONDRA_DESKTOP_IN_PROCESS;
    process.env.ONDRA_DESKTOP_IN_PROCESS = '1';
    t.after(() => {
        if (previous === undefined) delete process.env.ONDRA_DESKTOP_IN_PROCESS;
        else process.env.ONDRA_DESKTOP_IN_PROCESS = previous;
    });
    const h = await harness();
    for (const name of ['dsh-agent', 'dsh-session', 'dsh-session-projection', 'dsh-system-prompt', 'dsh-tools', 'dsh-tool-executor-native', 'dsh-llm', 'dsh-agent-loop']) await h.core(name);
    await h.plugin('store-sqlite', { path: path.join(home, 'tool-turn.sqlite') });
    await h.plugin('memory-core');
    await h.plugin('persona-loader');
    await h.plugin('persona-core');
    await h.loader.create({ id: 'ondra-dialogue', name: pathToFileURL(pluginPath('dialogue')).href });
    await h.loader.await();
    const relationship = await h.plugin('relationship');
    let executions = 0;
    const requests = [], errors = [];
    for (const name of ['read', 'edit', 'web_fetch', 'brand_new_capability']) h.ctx.tools.register({
        name, description: `local fixture ${name}`, parameters: { type: 'object', properties: {} },
        output: { schema: { type: 'object' }, render: () => [{ type: 'text', text: 'local fixture result' }] },
        execute: async () => {
            executions++;
            // Old desktop profiles request this restart while the first turn can already be in flight.
            await h.plugin('boot-settle', {
                services: ['ondra-store-sqlite'], targets: ['ondra-dialogue'], graceMs: 0,
            });
            return {};
        },
    });
    await h.plugin('organ-gate', { mode: 'enforce', minToolsToGate: 1, minKeepTools: 1, maxDenyRatio: 0.9 });
    const filter = await h.plugin('filter-chain', { reviewEnabled: false });
    class Fixture extends LlmAdapter {
        async *stream(request) {
            requests.push(request);
            assert.deepEqual(request.tools.map(t => t.name).sort(), [
                'brand_new_capability', 'list_persona_references', 'read', 'read_persona_reference',
            ]);
            if (requests.length === 1) {
                yield { type: 'block-end', index: 0, block: { type: 'tool-call', id: 'fixture-call', name: 'read', arguments: '{}' } };
                yield { type: 'finish', reason: { kind: 'tool-calls' } };
            } else yield* textStream('本地内容看过了。');
        }
    }
    h.ctx.llm.registerAdapter(['fixture'], new Fixture());
    h.ctx.on('agent/error', ({ error }) => errors.push(error));
    const handle = await h.ctx.agents.create({ sessionId: 'real-tool-fixture', agentOptions: { provider: 'fixture', model: 'local-only' } });
    handle.agent.send(user('读文件'), 'next-turn', true);
    await handle.agent.whenIdle();
    assert.deepEqual(errors, []);
    assert.equal(requests.length, 2);
    assert.equal(executions, 1);
    for (const request of requests) {
        const system = JSON.stringify(request.messages.filter(m => m.role === 'system'));
        assert.equal(system.match(/【相处分寸】/g)?.length, 1);
        assert.equal(system.match(/【接话参考】/g)?.length, 1);
    }
    assert.equal(relationship.read().interactions, 1, 'a tool continuation is part of the same exchange');
    assert.equal(filter.stats().runs, 1, 'tool-only response is not text-filtered');
    const results = handle.agent.session.snapshotEvents(0).filter(e => e.type === 'tool/result');
    assert.equal(results.length, 1);
    await handle.dispose();
});

test('登记生活变动后能接着回复，重新打开会话仍能看到变动且不会重复登记', async t => {
    const h = await harness();
    await h.core('dsh-session-persistence-jsonl', { root: path.join(home, 'life-sessions'), compression: 'none' });
    for (const name of ['dsh-agent', 'dsh-session', 'dsh-session-projection', 'dsh-system-prompt',
        'dsh-tools', 'dsh-tool-executor-native', 'dsh-llm', 'dsh-agent-loop']) await h.core(name);
    const personaId = 'life-fixture';
    h.ctx.provide('ondra-persona-core', { stats: () => ({ personaId }) });
    await h.plugin('path-layout', { root: path.join(home, 'life-profile') });
    await h.plugin('store-sqlite', { path: path.join(home, 'life.sqlite') });
    await h.plugin('memory-core');
    await h.plugin('clock', { timeZone: 'Asia/Shanghai' });
    await h.plugin('life-rhythm');
    const daily = await h.plugin('daily-life');
    t.mock.method(Date, 'now', () => Date.parse('2026-12-17T09:00:00+08:00'));
    daily.save(personaId, { revision: 0, enable: true, rules: [
        { scope: 'daily', title: '练琴', place: '学校', start: '14:00', end: '15:00' },
    ] });
    const requests = [], errors = [];
    class Fixture extends LlmAdapter {
        async *stream(request) {
            requests.push(request);
            if (requests.length === 1) {
                yield { type: 'block-end', index: 0, block: { type: 'tool-call', id: 'life-change',
                    name: 'record_life_change', arguments: JSON.stringify({ text: '发烧请假了', blocks: true }) } };
                yield { type: 'finish', reason: { kind: 'tool-calls' } };
            } else if (requests.length === 3) {
                yield { type: 'block-end', index: 0, block: { type: 'tool-call', id: 'life-rest',
                    name: 'record_life_change', arguments: JSON.stringify({ text: '我决定在家静养两天' }) } };
                yield { type: 'finish', reason: { kind: 'tool-calls' } };
            } else yield* textStream(requests.length === 2 ? '请过假了。' : '今天不练了，我决定在家静养两天。');
        }
    }
    h.ctx.llm.registerAdapter(['fixture'], new Fixture());
    h.ctx.on('agent/error', ({ error }) => errors.push(error));
    const sessionId = 'daily-life-chat', agentOptions = { provider: 'fixture', model: 'local-only' };
    const first = await h.ctx.agents.create({ sessionId, agentOptions });
    try {
        first.agent.send(user('你请假了吗？'), 'next-turn', true);
        await first.agent.whenIdle();
        assert.deepEqual(errors, []);
        assert.equal(daily.view(personaId).items[0].status, 'cancelled');
        const content = requests[1].messages.find(m => m.role === 'tool').content;
        assert.equal(content[0].type, 'text');
        assert.equal(JSON.parse(content[0].text)[0].change, '发烧请假了');
        assert.deepEqual(daily.shareNotes(personaId, Date.now()).map(note => note.text), ['发烧请假了']);
    } finally { await first.dispose(); }
    const next = await h.ctx.agents.resume({ resumeSessionId: sessionId, agentOptions });
    try {
        next.agent.send(user('那下午还练吗？'), 'next-turn', true);
        await next.agent.whenIdle();
        assert.deepEqual(errors, []);
        assert.deepEqual(requests[2].messages.find(m => m.role === 'tool').content,
            requests[1].messages.find(m => m.role === 'tool').content);
        const replies = next.agent.session.snapshotEvents(0).filter(e => e.type === 'assistant/message')
            .flatMap(e => e.data.message.content.filter(b => b.type === 'text').map(b => b.text));
        assert.deepEqual(replies, ['请过假了。', '今天不练了，我决定在家静养两天。']);
        const events = daily.view(personaId).experiences;
        assert.equal(events.length, 2);
        assert.equal(events[0].disclosures, undefined);
        assert.deepEqual(events[1].disclosures.map(item => item.source), ['chat-reply']);
        assert.deepEqual(daily.shareNotes(personaId, Date.now()).map(note => note.text), ['发烧请假了']);
    } finally { await next.dispose(); }
});

test('real agent batches give a heart-to-heart bonus only to completed user exchanges and keep it out of chat', async t => {
    const h = await harness();
    for (const name of ['dsh-agent', 'dsh-session', 'dsh-session-projection', 'dsh-system-prompt', 'dsh-tools', 'dsh-tool-executor-native', 'dsh-llm', 'dsh-agent-loop']) await h.core(name);
    const previous = globalThis.__ondraIntakeQueue;
    globalThis.__ondraIntakeQueue = { turns: [], loaded: true };
    t.after(() => { globalThis.__ondraIntakeQueue = previous; });
    const requests = [], extractions = [], errors = [];
    const first = '我其实挺怕这次选不上。';
    const last = '上回说我没天分的是我爸，我还想证明给他看。';
    const parts = [{ messageIndex: 0, quote: '我其实挺怕这次选不上' }, { messageIndex: 2, quote: '我还想证明给他看' }];
    const answers = [
        { facts: [], heartTalks: [parts, parts] },
        { facts: [], heartTalks: [[{ messageIndex: 1, quote: '我懂了' }, { messageIndex: 2, quote: '去吃饭' }]] },
    ];
    let finish;
    const pending = new Promise(resolve => { finish = resolve; });
    h.ctx.provide('magpie', { available: true, async complete(input) {
        extractions.push(input);
        if (extractions.length === 1) await pending;
        return { text: JSON.stringify(answers.shift()) };
    } });
    await h.plugin('store-sqlite', { path: path.join(home, 'heart-talk.sqlite') });
    await h.plugin('persona-loader');
    await h.plugin('persona-core');
    await h.plugin('memory-core');
    await h.plugin('memory-extract');
    await h.plugin('memory-dedupe');
    const intake = await h.plugin('memory-intake', { batchSize: 2 });
    const relationship = await h.plugin('relationship');
    await h.plugin('dialogue');
    class Fixture extends LlmAdapter {
        stream(request) {
            requests.push(request);
            return textStream(requests.length === 1 ? '你很在乎这次机会？' : '我懂了。');
        }
    }
    h.ctx.llm.registerAdapter(['fixture'], new Fixture());
    h.ctx.on('agent/error', ({ error }) => errors.push(error));
    const handle = await h.ctx.agents.create({ sessionId: 'real-talk-fixture', agentOptions: { provider: 'fixture', model: 'local-only' } });
    const send = async text => {
        handle.agent.send(user(text), 'next-turn', true);
        await handle.agent.whenIdle();
        await new Promise(resolve => setImmediate(resolve));
    };
    await send(first);
    assert.equal(extractions.length, 0);
    await send(last);
    assert.equal(extractions.length, 1, JSON.stringify(intake.stats()));
    assert.equal(extractions[0].purpose, 'memory-extract');
    assert.match(extractions[0].system, /heartTalks/);
    assert.ok(extractions[0].messages[0].content.includes(first));
    const base = relationship.read();
    assert.equal(base.interactions, 2);
    assert.equal(base.heartTalks, 0);
    finish();
    await new Promise(resolve => setImmediate(resolve));
    const awarded = relationship.read();
    assert.equal(awarded.heartTalks, 1, JSON.stringify(intake.stats()));
    assert.equal(awarded.interactions, 2);
    assert.ok(awarded.intimacy > base.intimacy && awarded.trust > base.trust);
    await send('现在有点饿。');
    await send('去吃饭。');
    assert.equal(relationship.read().heartTalks, 1, 'assistant text is not user evidence');
    assert.equal(relationship.read().interactions, 4);
    assert.equal(extractions.length, 2, 'reuse exactly one extraction per batch');
    assert.equal(requests.length, 4);
    assert.doesNotMatch(JSON.stringify(requests.map(r => r.messages)), /heartTalks|谈心奖励|关系加分/);
    assert.deepEqual(errors, []);
    await handle.dispose();
});

test('真实会话登记、回忆、兑现及重问只走原提炼批次，角色接话能看到最新状态', async () => {
    const h = await harness();
    for (const name of ['dsh-agent', 'dsh-session', 'dsh-session-projection', 'dsh-system-prompt',
        'dsh-tools', 'dsh-tool-executor-native', 'dsh-llm', 'dsh-agent-loop']) {
        await h.core(name, name === 'dsh-system-prompt' ? {includeRuntimeContext:false,includeHarnessIdentity:false} : {});
    }
    const original = '我答应你明天把白榆湾的照片发给你';
    const done = '答应你的白榆湾照片我已经发给你了';
    const plan = '今晚我会去北港车站值班';
    const asks = [], extractions = [], errors = [];
    h.ctx.provide('magpie', {available:true, async complete(request) {
        const index = extractions.push(request);
        if (index === 3) return {text:JSON.stringify({
            facts:[{purpose:'episode',category:'event',subject:'user',text:'用户今晚会去北港车站值班',
                evidence:[{messageIndex:2,quote:plan}]}],
            promises:[{action:'open',mode:'direct',messageIndex:2,quote:plan,task:'去北港车站值班'}],
        })};
        const promises = index === 1 ? [{action:'open',messageIndex:0,quote:original}]
            : [{action:'kept',ref:'P1',messageIndex:2,quote:done}];
        return {text:JSON.stringify({facts:[],promises})};
    }});
    await h.plugin('store-sqlite',{path:path.join(home,'promises.sqlite')});
    for (const name of ['persona-loader','persona-core','memory-core','memory-pool','memory-extract',
        'memory-dedupe','memory-recall','memory-prospective','prompt-inject','inject-dedupe']) await h.plugin(name);
    const plans = h.ctx.get('ondra-memory-prospective');
    const intake = await h.plugin('memory-intake',{batchSize:2});
    const relationship = await h.plugin('relationship');
    await h.plugin('dialogue');
    class Fixture extends LlmAdapter {
        stream(request) { asks.push(request); return textStream('好呀。'); }
    }
    h.ctx.llm.registerAdapter(['fixture'],new Fixture());
    h.ctx.on('agent/error',({error}) => errors.push(error));
    const handle = await h.ctx.agents.create({sessionId:'promise-test',agentOptions:{provider:'fixture',model:'local-only'}});
    const send = async text => {
        handle.agent.send(user(text),'next-turn',true);
        await handle.agent.whenIdle();
        await new Promise(resolve => setImmediate(resolve));
        assert.deepEqual(errors,[]);
        const current = asks.at(-1).messages.findLast(m => m.source?.kind === 'runtime-context');
        return current?.content.map(b => b.text).join('\n') ?? '';
    };
    try {
        await send(original);
        const p = plans.listOpen()[0].promise;
        await send('我还在挑风景照');
        assert.equal(extractions.length,1);
        const before = relationship.read();
        const question = '你记得我答应过的白榆湾照片吗？';
        assert.match(await send(question),/用户答应的事，待兑现/);
        await send(done);
        assert.equal(plans.promiseOf(p.id).state,'kept',JSON.stringify(intake.stats()));
        assert.equal(relationship.read().trust,before.trust+0.02);
        assert.equal(plans.dueForReminder(p.dueAt).length,0);
        const context = await send(question);
        assert.match(context,/用户答应的事，已兑现/);
        assert.doesNotMatch(context,/待兑现|P1|promises|deceived|信任加/);
        assert.equal(extractions.length,2);
        assert.equal(asks.length,5);
        assert.equal(relationship.read().interactions,5);
        await send(plan);
        assert.deepEqual(plans.listOpen(),[]);
        assert.doesNotMatch(extractions.at(-1).messages[0].content,/^P\d+ /m);
        const recalled = await send('我今晚在北港车站做什么来着？');
        assert.match(recalled,/北港车站值班/);
        assert.doesNotMatch(recalled,/待兑现|用户答应的事|说好的事/);
        assert.equal(extractions.length,3);
    } finally { await handle.dispose(); }
});

test('Flash uses the larger extraction allowance only by default and propagates truncation through Magpie', async () => {
    const magpie = file => import(libUrl('cordis-plugin-ondra-magpie',file));
    const { MagpieService } = await magpie('service.js');
    const { DEFAULT_CONFIG } = await magpie('settings.js');
    for (const [model, options, expected] of [
        ['deepseek-flash', {}, 4096],
        ['deepseek-flash', {maxTokens:1200}, 1200],
        ['deepseek-flash', {'max-tokens':960}, 960],
        ['other-model', {}, 1200],
    ]) {
        const h = await harness();
        await h.core('dsh-llm');
        const sent = [];
        class Fixture extends LlmAdapter {
            async *stream(request) {
                sent.push(request);
                for await (const chunk of textStream('{"facts":[]}')) {
                    yield chunk.type === 'finish' && sent.length === 1
                        ? {type:'finish',reason:{kind:'max-tokens'}} : chunk;
                }
            }
        }
        h.ctx.llm.registerAdapter(['magpie-user-api'], new Fixture());
        const hub = new MagpieService({settings:DEFAULT_CONFIG,discoverExternal:false,getBranch:key=>h.ctx.get('magpie-'+key)});
        h.ctx.provide('magpie',hub);
        await h.ctx.plugin(await magpie('user-api.js'),{model});
        await h.plugin('store-sqlite',{path:path.join(home,'allowance-'+expected+'-'+model+'.sqlite')});
        await h.plugin('memory-core');
        await h.plugin('config-schema');
        const extract = await h.plugin('memory-extract',options);
        const message = {turnId:'test',messages:[{role:'user',text:'我参加了海风影展'}]};
        assert.equal((await extract.propose(message)).reason,'truncated');
        assert.equal(sent.length,1,'截断后不能立即补调');
        assert.equal((await extract.propose(message)).ok,true);
        await hub.complete({messages:[{role:'user',content:'普通聊天'}],maxTokens:580});
        assert.deepEqual(sent.map(r=>r.maxTokens),[expected,expected,580]);
    }
});

async function eventHarness() {
    const h = await harness();
    for (const name of ['dsh-agent', 'dsh-session', 'dsh-session-projection', 'dsh-system-prompt',
        'dsh-tools', 'dsh-tool-executor-native', 'dsh-llm', 'dsh-agent-loop']) {
        await h.core(name, name === 'dsh-system-prompt' ? {includeRuntimeContext:false,includeHarnessIdentity:false} : {});
    }
    return h;
}

test('real agent refreshes a committed event from private extraction without injecting retrieval aliases', async () => {
    const h = await eventHarness();
    const lines = ['我把白榆湾那组照片投给海风影展了。', '评委发名单了，我拿到了银奖。'];
    const facts = [
        { text: '用户在海风影展投稿。', cues: ['照片参展'] },
        { text: '用户在海风影展拿到银奖。', cues: ['摄影比赛获奖'], related: { ref: 'R1', mode: 'continue' } },
    ];
    const extractions = [], requests = [], errors = [];
    let reminders = 0;
    h.ctx.provide('ondra-memory-prospective', {available:true, dueForReminder() {
        reminders++;
        return [{promise:{id:'optional',text:'额外提醒'},hoursLeft:1,urgency:1}];
    }});
    h.ctx.provide('magpie', { available: true, async complete(request) {
        const index = extractions.push(request) - 1;
        return { text: JSON.stringify({ facts: [{ ...facts[index], subject:'user', category:'event', purpose:'episode',
            evidence:[{messageIndex:0,quote:lines[index]}] }] }) };
    } });
    await h.plugin('store-sqlite', { path: path.join(home, 'event.sqlite') });
    await h.plugin('persona-loader');
    await h.plugin('persona-core');
    const core = await h.plugin('memory-core');
    for (const name of ['memory-graph','memory-pool','memory-extract','memory-dedupe','memory-recall',
        'prompt-inject','inject-dedupe']) await h.plugin(name);
    const intake = await h.plugin('memory-intake', { batchSize:12 });
    const sessionId = 'real-event-fixture';
    for (const [index,text] of lines.entries()) {
        const stored = await intake.ingest({turnId:'prior-'+index, at:Date.now()-(2-index)*86400000,
            historyOwner:{sessionId,personaId:core.ownerKey},lines:[{role:'user',text}]}, 30*60000);
        assert.equal(stored.facts,1);
    }
    assert.match(extractions[1].messages[0].content,/R1.*影展/);
    const ledger = h.ctx.get('ondra-inject-dedupe');
    const ended = [];
    h.ctx.on('session/event', (session,event) => {
        if (session.id === sessionId && event.type === 'turn/end')
            ended.push({kind:event.data.reason.kind,...ledger.snapshot(sessionId)});
    });
    let outcome;
    class Fixture extends LlmAdapter {
        async *stream(request) {
            requests.push(request);
            if (outcome === 'aborted') handle.agent.cancel({kind:'user'});
            if (outcome === 'error') throw new Error('synthetic failure');
            yield* textStream('嗯。');
        }
    }
    h.ctx.llm.registerAdapter(['fixture'], new Fixture());
    h.ctx.on('agent/error', ({error})=>errors.push(error));
    const handle = await h.ctx.agents.create({sessionId,agentOptions:{provider:'fixture',model:'local-only'}});
    async function send(text, kind = 'completed') {
        outcome = kind;
        handle.agent.send(user(text), 'next-turn', true);
        await handle.agent.whenIdle();
        assert.equal(ended.at(-1).kind, kind);
        assert.equal(ended.at(-1).pending, 0, 'turn/end 已经收尾，不依赖 idle');
        if (kind === 'error') assert.match(String(errors.shift()),/synthetic failure/);
        assert.deepEqual(errors, []);
        // DSH 将动态段放在运行时快照里，完全相同的快照只保留一次，空快照终止上一段。
        const current = requests.at(-1).messages.findLast(m=>m.source?.kind==='runtime-context');
        return current?.content.map(b=>b.text).join('\n') ?? '';
    }
    try {
        for (const kind of ['aborted','error']) {
            assert.match(await send('上次的摄影比赛',kind),/银奖/);
            assert.equal(ledger.snapshot(sessionId).seenCount,0);
            assert.doesNotMatch(await send('那最后怎么样了？'),/银奖/);
        }
        const first = await send('还记得我上次参加的摄影比赛吗？');
        assert.ok(ended.at(-1).seenCount > 0);
        assert.match(first,/海风影展/);
        assert.doesNotMatch(first,/摄影比赛获奖|照片参展/);
        assert.match(await send('那最后怎么样了？'),/银奖/);
        assert.match(await send('然后呢？'),/银奖/);
        assert.doesNotMatch(await send('有下文吗？'),/海风影展|银奖/);
        const signup = core.listFacts().find(row=>row.text.includes('投稿'));
        const forget = await h.plugin('forget-right');
        const plan = forget.plan({kind:'fact',values:[signup.id],reason:'撤回投稿，保留获奖'});
        forget.execute(plan,{confirm:'forget'});
        ledger.releaseAll('compaction');
        // 已发送的上下文也可能仍在会话里。连同新注入一起按出站规则检查。
        assert.match(await send('还记得我的银奖吗？'),/银奖/);
        const projected = core.projectModelRequest(requests.at(-1));
        const outgoing = JSON.stringify(projected.messages.map(m=>m.content));
        assert.doesNotMatch(outgoing,/海风影展|白榆湾|摄影比赛获奖/);
        assert.match(outgoing,/拿到了银奖/);
        assert.equal(extractions.length,2);
        assert.equal(reminders,0,'精简宿主不应顺带开启可选的自动提醒');
        assert.ok(!JSON.stringify(requests).includes('额外提醒'));
    } finally {
        await handle.dispose();
    }
});

test('real agent reads the outcome and ordered history of a multi-batch event after reopening SQLite', async () => {
    const sessionId = 'application-fixture';
    const file = path.join(home,'application.sqlite');
    const steps = [
        ['我向青禾设计院投了简历。','open'],
        ['今天参加了第一轮面试。','step'],
        ['笔试通过了！','milestone'],
        ['人事让我补交毕业证明。','step'],
        ['收到录用通知啦。','milestone'],
        ['今天已正式入职。','result'],
    ];
    const extractions = [], requests = [], errors = [];
    async function boot() {
        const h = await eventHarness();
        h.ctx.provide('magpie', {available:true, async complete(q) {
            const batch = extractions.push(q)-1;
            const lines = q.messages[0].content.split('\n');
            const previous = lines.find(line=>/^R\d /.test(line) && line.includes('青禾设计院'));
            const ref = batch ? previous?.split(' ')[0] : 'N1';
            const facts = steps.slice(2*batch,2*batch+2).map(([quote,stage],i)=>({
                purpose:'episode', category:'event', subject:'user', text:quote, event:{ref,stage},
                evidence:[{messageIndex:i?22:0,quote}],
            }));
            return {text:JSON.stringify({facts})};
        }});
        await h.plugin('store-sqlite',{path:file});
        for (const name of ['persona-loader','persona-core','memory-core','memory-graph','memory-pool',
            'memory-extract','memory-dedupe','memory-recall','memory-prospective','prompt-inject','inject-dedupe'])
            await h.plugin(name);
        await h.plugin('memory-intake',{batchSize:12});
        return h;
    }
    const first = await boot();
    const intake = first.ctx.get('ondra-memory-intake');
    const historyOwner = {sessionId,personaId:first.ctx.get('ondra-memory-core').ownerKey};
    const startAt = Date.now()-3600000;
    for (let i=0;i<36;i++) {
        const step = Math.floor(i/12)*2 + Number(i%12===11);
        const text = [0,11].includes(i%12) ? steps[step][0] : '嗯，知道了。';
        const saved = await intake.ingest({turnId:'job-'+i,historyOwner,at:startAt+i*50000,
            lines:[{role:'user',text},{role:'assistant',text:'好呀。'}]},50000);
        assert.equal(saved.facts,i%12===11 ? 2 : 0);
    }
    assert.equal(extractions.length,3);
    for (const [i,q] of extractions.entries()) {
        assert.match(q.system,/"event"/);
        if (i) assert.match(q.messages[0].content,/^R\d .*青禾设计院/m);
    }
    const records = first.ctx.get('ondra-store-sqlite').select('memory_event_member');
    assert.equal(records.length,6);
    assert.equal(new Set(records.map(r=>r.event_id)).size,1);
    await first.ctx.fiber.dispose();
    contexts.splice(contexts.indexOf(first.ctx),1);
    const h = await boot();
    class Fixture extends LlmAdapter {
        stream(request) { requests.push(request); return textStream('我记得。'); }
    }
    h.ctx.llm.registerAdapter(['fixture'],new Fixture());
    h.ctx.on('agent/error',({error})=>errors.push(error));
    const handle = await h.ctx.agents.create({sessionId,agentOptions:{provider:'fixture',model:'local-only'}});
    async function send(text) {
        handle.agent.send(user(text),'next-turn',true);
        await handle.agent.whenIdle();
        await new Promise(resolve=>setImmediate(resolve));
        assert.deepEqual(errors,[]);
        const current = requests.at(-1).messages.findLast(m=>m.source?.kind==='runtime-context');
        return current?.content.map(b=>b.text).join('\n') ?? '';
    }
    try {
        const outcome = await send('青禾设计院最后怎么样了？');
        assert.match(outcome,/青禾设计院[\s\S]*正式入职/);
        assert.doesNotMatch(outcome,/笔试|毕业证明/);
        const full = await send('从头讲讲');
        let last = -1;
        for (const [quote] of steps) {
            const pos = full.indexOf(quote);
            assert.ok(pos>last,full);
            last = pos;
        }
        assert.deepEqual(h.ctx.get('ondra-memory-prospective').listOpen(),[]);
        assert.equal(requests.length,2);
        assert.equal(extractions.length,3);
        const visible = JSON.stringify([...requests.map(r=>r.messages),...extractions.map(q=>q.messages)]);
        for (const r of records) for (const id of [r.fact_id,r.event_id,r.version_id]) assert.ok(!visible.includes(id));
    } finally { await handle.dispose(); }
});

test('real agent uses event annotations from the same graph after SQLite restart', async () => {
    const {annotated} = JSON.parse(fs.readFileSync(new URL('./support/event_annotations_photo.json', import.meta.url)));
    const requests = [], extractions = [], errors = [];
    const sessionId = 'event-annotations';
    async function boot() {
        const h = await eventHarness();
        h.ctx.provide('magpie', {available:true, async complete(request) {
            extractions.push(request);
            return {text:JSON.stringify({facts:annotated})};
        }});
        await h.plugin('store-sqlite',{path:path.join(home,'event-annotations.sqlite')});
        for (const name of ['config-schema','persona-loader','persona-core','memory-core','memory-graph','memory-pool',
            'memory-extract','memory-dedupe','memory-recall','prompt-inject','inject-dedupe'])
            await h.plugin(name,name==='memory-graph'?{'event-annotations':true}:{});
        await h.plugin('memory-intake',{batchSize:annotated.length});
        return h;
    }
    const first = await boot();
    const historyOwner = {sessionId,personaId:first.ctx.get('ondra-memory-core').ownerKey};
    const startAt = Date.now()-3600000;
    for (const [i,fact] of annotated.entries()) {
        await first.ctx.get('ondra-memory-intake').ingest({turnId:'photo-'+i,historyOwner,at:startAt+i*5000,
            lines:[{role:'user',text:fact.evidence[0].quote}]},5000);
    }
    assert.equal(extractions.length,1);
    assert.match(extractions[0].system,/同一条经历只写一次/);
    await first.ctx.fiber.dispose();
    contexts.splice(contexts.indexOf(first.ctx),1);
    const h = await boot();
    class Fixture extends LlmAdapter {
        stream(request) { requests.push(request); return textStream('好。'); }
    }
    h.ctx.llm.registerAdapter(['fixture'],new Fixture());
    h.ctx.on('agent/error',({error})=>errors.push(error));
    const handle = await h.ctx.agents.create({sessionId,agentOptions:{provider:'fixture',model:'local-only'}});
    try {
        for (const [query,expected] of [
            ['摄影比赛最后什么结果？',[0,2]],
            ['从头讲讲摄影比赛的经过',[0,1,2]],
            ['摄影比赛时我和小林吵架，后来怎么样了？',[1,3]],
            ['我和小林的关系是怎么变的？',[1,3,4,5]],
            ['上次我说小林怎么样了？',[5]],
        ]) {
            handle.agent.send(user(query),'next-turn',true);
            await handle.agent.whenIdle();
            await new Promise(resolve=>setImmediate(resolve));
            assert.deepEqual(errors,[]);
            const current = requests.at(-1).messages.findLast(m=>m.source?.kind==='runtime-context');
            const body = current?.content.map(b=>b.text).join('\n') ?? '';
            const found = annotated.flatMap((f,i)=>body.includes(f.text)?[i]:[]).sort((a,b)=>
                body.indexOf(annotated[a].text)-body.indexOf(annotated[b].text));
            assert.deepEqual(found,expected,query+'\n'+body);
            assert.doesNotMatch(body,/peerRef|alsoIn|[0-9a-f]{8}-[0-9a-f]{4}-/);
        }
        assert.equal(extractions.length,1);
        assert.equal(requests.length,5);
    } finally { await handle.dispose(); }
});

test('real agent loop claims input, assembles persona/recall and commits only filtered output', async () => {
    const h = await harness();
    for (const name of ['dsh-agent', 'dsh-session', 'dsh-session-projection', 'dsh-system-prompt', 'dsh-tools', 'dsh-tool-executor-native', 'dsh-llm', 'dsh-agent-loop']) await h.core(name);
    const queries = [], requests = [], errors = [], frames = [];
    const store = await h.plugin('store-sqlite', { path: path.join(home, 'conversation.sqlite') });
    const relationship = await h.plugin('relationship');
    await h.plugin('dialogue');
    h.ctx.provide('ondra-memory-recall', { available: true, search({ text }) { queries.push(text); return { ok: true, hits: [] }; } });
    await h.plugin('memory-core');
    await h.plugin('prompt-inject'); await h.plugin('crisis');
    await h.plugin('persona-loader'); await h.plugin('persona-core'); await h.plugin('persona-vars'); await h.plugin('persona-assemble');
    const filter = await h.plugin('filter-chain', { reviewEnabled: false });
    class Fixture extends LlmAdapter {
        stream(request) {
            requests.push(request);
            return textStream(requests.length === 1 ? '【草稿】内部占位。我记住这件事了，明天再聊。' : '你是我的好朋友。');
        }
    }
    h.ctx.llm.registerAdapter(['fixture'], new Fixture());
    h.ctx.on('agent/error', ({ error }) => errors.push(error));
    h.ctx.on('agent/assistant-stream', ({ frame }) => frames.push(frame));
    const handle = await h.ctx.agents.create({ sessionId: 'real-loop-fixture', agentOptions: { provider: 'fixture', model: 'local-only' } });
    const agent = handle.agent;
    const question = '我和阿沐去过宁波吗？';
    agent.send(user(question), 'next-turn', true);
    await agent.whenIdle();
    assert.deepEqual(errors, []);
    assert.equal(requests.length, 1);
    assert.deepEqual(queries, [question, question], 'core assembles once then refreshes runtime context once');
    assert.ok(requests[0].messages.some(m => m.role === 'system' && m.content.some(b => b.type === 'text' && b.text.includes('鲸'))));
    const replies = agent.session.snapshotEvents(0).filter(e => e.type === 'assistant/message');
    assert.equal(replies.length, 1);
    assert.equal(replies[0].data.message.content.find(b => b.type === 'text').text, '我记住这件事了，明天再聊。');
    assert.equal(filter.stats().runs, 1);
    assert.ok(frames.length > 0);
    assert.ok(!JSON.stringify(frames).includes('内部占位'), 'unfiltered draft never reaches live UI');
    assert.equal(h.ctx.get('ondra-crisis').stats().assessments, 1);
    // The prefix is stable. A change in one dimension alone must reach the next request.
    assert.equal(relationship.read().interactions, 1);
    const header = request => request.messages.filter(m => m.role === 'system')
        .flatMap(m => m.content).map(b => b.text).join('\n');
    assert.equal(header(requests[0]).match(/【相处分寸】/g)?.length, 1);
    assert.equal(header(requests[0]).match(/【只用于回答往事】/g)?.length, 1);
    assert.doesNotMatch(header(requests[0]), /阿沐/, '用户问句不能拼入系统提示');
    assert.match(header(requests[0]), /本地互动记录尚少/);
    assert.doesNotMatch(header(requests[0]), /不急于交底|私人话题让对方先开口/);
    store.runSql('UPDATE relationship SET trust = ? WHERE peer_id = ?', [0.8, relationship.peerId]);
    agent.send(user('昨天和阿沐去跑步了，今天腿还酸。'), 'next-turn', true);
    await agent.whenIdle();
    assert.deepEqual(errors, []);
    assert.equal(requests.length, 2);
    assert.equal(relationship.read().interactions, 2);
    assert.equal(relationship.stage(), 1);
    assert.match(header(requests[1]), /愿意分享顾虑和不同看法/);
    assert.doesNotMatch(header(requests[1]), /本地互动记录尚少|【只用于回答往事】/);
    assert.equal(JSON.stringify(requests[1].messages).match(/【相处分寸】/g)?.length, 1);
    for (const request of requests) {
        assert.equal(header(request).match(/【接话参考】/g)?.length, 1);
        assert.doesNotMatch(JSON.stringify(request.messages.filter(m => m.role !== 'system')), /【接话参考】|【只用于回答往事】/);
    }
    // Reload an already-present prompt, then admit another turn: exactly one
    // contribution survives each dependency reload, with no stale input retained.
    await h.loader.resolve('prompt-inject').fiber.restart();
    await h.loader.await();
    const probe = fakeAgent(h.ctx, 'reload-probe');
    claim(h.ctx, probe, 1, user('即时挂载探针'));
    const prompt = await h.ctx.systemPrompt.assemble(assembleContextFor(probe));
    assert.equal(prompt.contexts.filter(c => c.name === 'ondra:injection').length, 1);
    assert.equal(queries.filter(q => q === '即时挂载探针').length, 1);
    await handle.dispose();
});
