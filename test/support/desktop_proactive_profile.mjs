import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';

const [home, endpoint, mode, installedProfile] = process.argv.slice(2);
const profile = path.join(home, '.ondra/dsh/profiles/ondra');
const stock = installedProfile ?? fileURLToPath(new URL('../../plugin-profile/', import.meta.url));
fs.cpSync(stock, profile, { recursive: true });
const config = path.join(profile, 'cordis.patch.yml');
let yaml = fs.readFileSync(config, 'utf8').replaceAll('\r\n', '\n');
function configure(plugin, values) {
    const name = "      name: '@ondra/cordis-plugin-ondra-" + plugin + "'\n";
    yaml = yaml.replace(name, name + '      config:\n' + values.map(v => '        ' + v + '\n').join(''));
}
const deadline = mode.startsWith('deadline');
configure('proactive-gate', mode === 'gate-off' ? ['enable: false'] : deadline ? ['idleMinutes: 25','dailyQuota: 0',
    ...(mode === 'deadline-quiet' ? ["quietStart: '13:00'","quietEnd: '13:06'"] : [])] : ['idleMinutes: 0']);
configure('proactive-quota', [deadline ? 'giveUpRate: 1' : 'giveUpRate: 0']);
if (mode === 'change-topic') configure('prompt-inject', ['timeMode: real']);
if (mode.endsWith('topics-off')) configure('proactive-reason', ['chatEnabled: false']);
if (mode.endsWith('extension-off')) {
    const line = "      name: '@ondra/cordis-plugin-ondra-daily-life'\n";
    yaml = yaml.replace(line, line + '      disabled: true\n');
}
fs.writeFileSync(config, yaml.replaceAll('http://127.0.0.1:3425/v1', endpoint));
// This fixture keeps the supplied loopback adapter active for both inference and warmup.
fs.writeFileSync(path.join(profile, 'desktop-model.patch.yml'), '[]\n');
const user = path.join(home, '.ondra/user');
fs.mkdirSync(user, { recursive: true });
const now = Date.parse(mode === 'quiet' ? '2026-12-07T18:00:00Z' : '2026-12-08T05:00:00Z');
if (deadline) {
    fs.writeFileSync(path.join(user,'proactive-state.json'),JSON.stringify({
        version:1, dayKey:'2026-12-08', dayCount:3, daySent:3, lastUserAt:now-3600000,
        mutedUntil:mode === 'deadline-muted' ? now + 6 * 60000 : 0,
    }));
}
if (mode === 'cooling') {
    fs.writeFileSync(path.join(user, 'proactive-reason.json'), JSON.stringify({
        version: 1, entries: ['local-ticket', 'local-hardware'].map(id =>
            ({ topic: 'recent:' + id, until: now + 72*3600000 })),
    }));
}
const db = new DatabaseSync(path.join(user, 'ondra.db'));
db.exec("CREATE TABLE relationship (peer_id TEXT PRIMARY KEY NOT NULL, trust REAL NOT NULL DEFAULT 0.05, stage INTEGER NOT NULL DEFAULT 1, known_days INTEGER NOT NULL DEFAULT 0, stage_since INTEGER NOT NULL DEFAULT 0, first_seen_at INTEGER NOT NULL DEFAULT 0, updated_at INTEGER NOT NULL DEFAULT 0) STRICT");
db.prepare('INSERT INTO relationship VALUES(?, ?, ?, 12, ?, ?, ?)').run('owner', 0.3, mode === 'stranger' || deadline ? 1 : 2, now-8*86400000, now-12*86400000, now-86400000);
db.close();
const notes = ['empty', 'daily-life', 'daily-flow', 'daily-share',
    'paused-reminder', 'self-reminder', 'settled-while-drafting'].includes(mode) ? [] : [
    { id: 'local-hardware', kind: 'read', label: '旧硬件', at: now-3600000, text: '翻过旧硬件的资料。' },
    { id: 'local-ticket', kind: 'read', label: '旧书', at: now-60000, text: '收旧书时掉出一张蓝色车票，背面画了一只没画完的鸭子。' },
    { id: 'local-tomorrow', kind: 'read', label: '还书', at: now+86400000, text: '明天准备还书。' }];
// The old rhythm log is retained even when the daily schedule has never been enabled.
fs.writeFileSync(path.join(user,'life-rhythm.json'), JSON.stringify({version:1, notes:[
    { id: 'legacy-only', at: now - 1000, kind: 'video', label: '旧硬件', text: '不应分享的旧作息笔记' },
]}));
if (notes.length && !deadline && !['legacy-off', 'daily-extension-off'].includes(mode)) {
    const hash = createHash('sha256').update('oh-jingjing').digest('hex').slice(0, 24);
    const day = { items: [], additions: [], experiences: notes, generation: 'done', lastAt: null };
    fs.writeFileSync(path.join(user, 'daily-life-' + hash + '.json'), JSON.stringify({
        version: 1, revision: 1, mode: 'enabled', autoSupplement: false,
        rules: [], versions: [], days: { '2026-12-08': day }, disruptions: [],
    }));
}
