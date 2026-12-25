import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { constants, DatabaseSync } from 'node:sqlite';
import { test } from 'node:test';
import { setImmediate } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';
import { StateStore } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-emotion-core/lib/store.js';
import { MemoryRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/repository.js';
import { completeConfig } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/settings.js';
import { TABLE_LINK_SPEC } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/schema.js';
import { RelationshipService, DEFAULT_CONFIG } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-relationship/lib/index.js';
import { checkSnapshot, vacuumInto } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-snapshot/lib/backup.js';
import { SqliteStore } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-store-sqlite/lib/port.js';
import { installStatusEvents } from '../tool/android_status/notify.mjs';
import { prepareAndroidStatus } from '../tool/android_status/prepare.mjs';

async function temporaryDirectory(t) {
  const dir = await mkdtemp(join(tmpdir(), 'ondra-status-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  return dir;
}

function fixture(t, { realSchema = false } = {}) {
  const db = new DatabaseSync(':memory:');
  const store = new SqliteStore(db, ':memory:', ':memory:', {}, false);
  t.after(() => store.close());
  if (!realSchema) {
    for (const name of ['memory_raw', 'memory_fact', 'memory_link', 'emotion_state', 'relationship', 'other']) {
      db.exec(`CREATE TABLE ${name}(id TEXT PRIMARY KEY, value TEXT)`);
    }
  }
  const events = [];
  const disposers = [];
  const services = new EventEmitter();
  const ctx = {
    get: key => key === 'ondra-store-sqlite' ? store : undefined,
    on(name, listener) {
      services.on(name, listener);
      return () => services.off(name, listener);
    },
  };
  const transport = {
    notify(method, params) {
      if (method === 'ondra.status.changed') assert.equal(db.isTransaction, false);
      events.push({ method, params });
    },
  };
  const enable = () => installStatusEvents(ctx, transport, disposers);
  return { db, store, events, enable, disposers, ctx, transport, services };
}

test('broadcasts only the committed topics, including later writes outside a turn', async t => {
  const { db, store, events, enable, disposers } = fixture(t);
  assert.equal(enable(), true);
  store.transaction(() => {
    store.raw.run('INSERT INTO memory_raw VALUES (?, ?)', 'id1', 'private message');
    store.raw.exec("INSERT INTO memory_fact VALUES ('id2', 'private fact')");
    store.raw.run("INSERT INTO relationship VALUES ('owner', 'private reading')");
    assert.deepEqual(events, []);
  });
  await Promise.resolve();
  assert.deepEqual(events, [
    { method: 'ondra.status.changed', params: { changed: ['memory', 'relationship'] } },
  ]);
  store.raw.run("INSERT INTO emotion_state VALUES ('id', 'private mood')");
  await Promise.resolve();
  assert.deepEqual(events.pop(), { method: 'ondra.status.changed', params: { changed: ['emotion'] } });
  store.raw.run("UPDATE memory_raw SET value = 'corrected'");
  store.raw.run("INSERT INTO memory_link VALUES ('id3', NULL)");
  store.raw.exec('DELETE FROM memory_fact');
  await Promise.resolve();
  assert.equal(events.length, 2);
  assert.deepEqual(events.at(-1).params.changed, ['memory']);
  assert.equal(db.prepare("SELECT count(*) n FROM main.sqlite_schema WHERE name LIKE 'ondra_status_%'").get().n, 0);
  store.raw.exec('DELETE FROM memory_link');
  disposers.pop()();
  store.raw.exec('DELETE FROM emotion_state');
  await Promise.resolve();
  assert.equal(events.length, 2);
  assert.equal(db.prepare("SELECT count(*) n FROM temp.sqlite_schema WHERE name LIKE 'ondra_status_%'").get().n, 0);
});

test('rolled back statements, savepoints, unrelated writes and reads do not wake listeners', async t => {
  const { store, events, enable } = fixture(t);
  assert.equal(enable(), true);
  assert.throws(() => store.transaction(() => {
    store.raw.exec("INSERT INTO memory_raw VALUES ('a', 'text')");
    throw new Error('rollback');
  }), /rollback/);
  assert.throws(() => store.raw.exec("INSERT INTO memory_raw VALUES ('b', NULL), ('b', NULL)"));
  store.raw.exec("INSERT INTO other VALUES ('c', NULL)");
  store.raw.run("UPDATE memory_raw SET value = 'test' WHERE id = 'missing'");
  store.raw.get('SELECT count(*) FROM memory_raw');
  await Promise.resolve();
  assert.deepEqual(events, []);
  store.transaction(() => {
    store.raw.exec("INSERT INTO relationship VALUES ('owner', NULL)");
    store.raw.exec("SAVEPOINT s; INSERT INTO memory_raw VALUES ('a', NULL); ROLLBACK TO s; RELEASE s");
  });
  await Promise.resolve();
  assert.deepEqual(events, [{ method: 'ondra.status.changed', params: { changed: ['relationship'] } }]);
});

test('an incomplete profile falls back without leaving triggers or blocking writes', async t => {
  const { db, store, enable, events } = fixture(t);
  db.exec('DROP TABLE relationship');
  assert.equal(enable(), false);
  store.raw.exec("INSERT INTO memory_raw VALUES ('a', NULL)");
  await Promise.resolve();
  assert.equal(store.raw.get('SELECT count(*) n FROM memory_raw').n, 1);
  assert.equal(db.prepare("SELECT count(*) n FROM temp.sqlite_schema WHERE name LIKE 'ondra_status_%'").get().n, 0);
  assert.deepEqual(events, []);
});

test('a repeated handshake cannot orphan triggers or steal events from a different transport', async t => {
  const { db, store, events, enable, ctx, transport, disposers } = fixture(t);
  assert.equal(enable(), true);
  assert.equal(enable(), true);
  assert.equal(installStatusEvents(ctx, { notify() {} }, []), false);
  assert.equal(disposers.length, 1);
  const result = store.raw.run("INSERT INTO memory_raw VALUES ('a', NULL), ('b', NULL)");
  await Promise.resolve();
  assert.deepEqual(result, { changes: 2, lastInsertRowid: 2 });
  assert.deepEqual({ ...db.prepare('SELECT changes() n, last_insert_rowid() id').get() }, { n: 2, id: 2 });
  assert.deepEqual(events, [{ method: 'ondra.status.changed', params: { changed: ['memory'] } }]);
  const stop = disposers.pop();
  store.raw.run('DELETE FROM memory_raw');
  stop();
  assert.equal(installStatusEvents(ctx, transport, disposers), true);
  stop();
  store.raw.run("INSERT INTO relationship VALUES ('owner', NULL)");
  await Promise.resolve();
  assert.deepEqual(events.slice(1), [{ method: 'ondra.status.changed', params: { changed: ['relationship'] } }]);
});

test('an object name collision leaves the other plugin and application writes intact', async t => {
  const { db, enable, events } = fixture(t);
  db.exec("CREATE TEMP TABLE ondra_status_pending(id TEXT); INSERT INTO ondra_status_pending VALUES ('owned')");
  assert.equal(enable(), false);
  assert.equal(db.prepare('SELECT id FROM temp.ondra_status_pending').get().id, 'owned');
  db.exec("INSERT INTO memory_raw VALUES ('id', NULL)");
  await Promise.resolve();
  assert.deepEqual(events, []);
});

test('a trigger blocked by the database is rejected before the first real write', {
  skip: !DatabaseSync.prototype.setAuthorizer,
}, t => {
  const { db, enable } = fixture(t);
  db.setAuthorizer((op, table, fn) => op === constants.SQLITE_FUNCTION && fn === 'ondra_status_mark'
    ? constants.SQLITE_DENY : constants.SQLITE_OK);
  assert.equal(enable(), false);
  db.exec("INSERT INTO memory_raw VALUES ('a', NULL)");
  assert.equal(db.prepare('SELECT count(*) n FROM memory_raw').get().n, 1);
});

for (const fault of ['marker removed', 'scheduler failed', 'notification rejected']) {
  test(`${fault} falls back once and preserves current and future writes`, async t => {
    const { db, store, events, enable, transport, services } = fixture(t);
    assert.equal(enable(), true);
    if (fault === 'marker removed') db.exec('DROP TABLE temp.ondra_status_pending');
    if (fault === 'scheduler failed') t.mock.method(globalThis, 'queueMicrotask', () => { throw Error('failed'); });
    if (fault === 'notification rejected') {
      const { notify } = transport;
      transport.notify = async (method, params) => {
        if (method === 'ondra.status.changed') throw Error('failed');
        notify(method, params);
      };
    }
    store.transaction(() => store.raw.exec("INSERT INTO memory_fact VALUES ('a', NULL), ('b', NULL)"));
    await setImmediate();
    store.raw.exec("INSERT INTO memory_fact VALUES ('c', NULL)");
    await setImmediate();
    assert.equal(store.raw.get('SELECT count(*) n FROM memory_fact').n, 3);
    assert.deepEqual(events, [{ method: 'ondra.status.unavailable', params: {} }]);
    assert.equal(services.listenerCount('internal/service'), 0);
    assert.equal(db.prepare("SELECT count(*) n FROM temp.sqlite_schema WHERE type='trigger'").get().n, 0);
  });
}

test('a suspended transaction remains under caller control and can be followed by a fresh subscription', async t => {
  const { db, enable, events, services, store } = fixture(t);
  assert.equal(enable(), true);
  db.exec("BEGIN; INSERT INTO memory_raw VALUES ('a', NULL)");
  await Promise.resolve();
  assert.equal(db.isTransaction, true);
  db.exec('ROLLBACK');
  assert.equal(enable(), true);
  await setImmediate();
  assert.equal(store.raw.get('SELECT count(*) n FROM memory_raw').n, 0);
  services.emit('internal/service', 'ondra-store-sqlite', store);
  db.exec("INSERT INTO memory_fact VALUES ('b', NULL)");
  await Promise.resolve();
  services.emit('internal/service', 'ondra-store-sqlite', undefined);
  db.exec('DELETE FROM memory_fact');
  await Promise.resolve();
  assert.deepEqual(events.map(e => e.method), [
    'ondra.status.unavailable', 'ondra.status.changed', 'ondra.status.unavailable',
  ]);
});

test('real plugin writes survive a snapshot opened on a connection without the observer', async t => {
  const file = join(await temporaryDirectory(t), 'backup.db');
  const { store, events, enable } = fixture(t, { realSchema: true });
  const memory = new MemoryRepository(store, completeConfig({}), console, Date.now);
  const emotion = new StateStore(store, console);
  const relationship = new RelationshipService({ store, log: console, settings: DEFAULT_CONFIG });
  memory.ensure();
  store.ensureTable(TABLE_LINK_SPEC);
  assert.ok(memory.available && emotion.ensure() && relationship.ensure());
  assert.equal(enable(), true);
  const turn = { turnId: 'test', role: 'user', text: 'private text', messageId: 'once' };
  const original = memory.appendTurn({ ...turn, facts: [{ text: 'private fact', category: 'misc', kind: 'fact' }] });
  assert.equal(memory.appendTurn(turn).id, original.id);
  assert.ok(emotion.save({ axes: {}, labels: {}, hormones: {}, dynamic: [], temperament: {}, settledAt: 1, updatedAt: 1 }));
  relationship.recordExchange('test', 'reply');
  await Promise.resolve();
  assert.deepEqual(events, [{ method: 'ondra.status.changed', params: { changed: ['emotion', 'memory', 'relationship'] } }]);
  vacuumInto(store.raw, file);
  assert.ok(checkSnapshot(store.raw, file).ok);
  const copy = new DatabaseSync(file);
  try {
    assert.equal(copy.prepare('SELECT count(*) n FROM v_raw_all').get().n, 1);
    assert.equal(copy.prepare('SELECT count(*) n FROM v_memory_active').get().n, 1);
    assert.equal(copy.prepare("SELECT count(*) n FROM sqlite_schema WHERE name LIKE 'ondra_status_%'").get().n, 0);
    assert.equal(copy.prepare("UPDATE memory_raw SET text = 'edited'").run().changes, 1);
    assert.equal(copy.prepare('PRAGMA quick_check').get().quick_check, 'ok');
    assert.equal(store.raw.get('SELECT text FROM memory_raw').text, turn.text);
  } finally {
    copy.close();
  }
});

test('the staged SDK still initializes without the optional module, including an opted-in client', async t => {
  const root = await temporaryDirectory(t);
  const lib = join(root, 'node_modules', '@deepseek-ai', 'dsh-sdk-jsonrpc-server', 'lib');
  await mkdir(lib, { recursive: true });
  await writeFile(join(lib, '..', 'package.json'), '{"type":"module"}');
  const file = join(lib, 'index.js');
  await writeFile(file, `export class Server {
    async initialize(params) {
      return { capabilities: { identifiedTurns: true, scheduledReceipts: true } };
    }
  }`);
  prepareAndroidStatus(root);
  const { ctx, transport, disposers } = fixture(t);
  const { Server } = await import(pathToFileURL(file));
  const server = Object.assign(new Server(), { ctx, transport, disposers });
  assert.equal((await server.initialize({})).capabilities.ondraStatusEvents, false);
  await rm(join(lib, 'ondra-status.mjs'));
  const result = await server.initialize({ capabilities: { ondraStatusEvents: true } });
  assert.deepEqual(result.capabilities, { identifiedTurns: true, scheduledReceipts: true, ondraStatusEvents: false });
  const identity = async () => (await server.initialize({
    capabilities: { ondraStatusEvents: true, ondraPersona: true },
  })).capabilities.ondraPersonaId;
  assert.equal(await identity(), null);
  const stats = { available: false, personaId: 'hero', skillPresent: false };
  ctx.get = key => key === 'ondra-persona-core' ? { stats: () => stats } : undefined;
  assert.equal(await identity(), null);
  stats.available = stats.skillPresent = true;
  assert.equal(await identity(), 'hero');
  assert.equal(disposers.length, 0);
});
