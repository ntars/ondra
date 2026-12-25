// Loaded on demand by the staged Android SDK server. Nothing from this
// observer is installed in the persistent schema or copied to backups.
const topics = new Map([
  ['memory_raw', 'memory'],
  ['memory_fact', 'memory'],
  ['memory_link', 'memory'],
  ['emotion_state', 'emotion'],
  ['relationship', 'relationship'],
]);
const allowed = new Set(topics.values());
const connections = new WeakMap();

// Node cannot unregister an SQLite function. Keep one inert dispatcher per
// connection, without retaining a stopped transport or replacing another UDF.
function dispatcher(db) {
  let slot = connections.get(db);
  if (!slot) {
    if (db.prepare("SELECT 1 FROM pragma_function_list WHERE name = 'ondra_status_mark'").get()) {
      return null;
    }
    slot = {};
    db.function('ondra_status_mark', topic => {
      if (allowed.has(topic)) slot.owner?.mark(topic);
      return null;
    });
    connections.set(db, slot);
  }
  return slot;
}

function detach(db, slot) {
  if (slot.owner || !db.isOpen || db.isTransaction) return;
  while (slot.cleanup?.length) {
    try { db.exec(slot.cleanup.pop()); } catch { /* SQLite drops TEMP objects on close. */ }
  }
}

export function installStatusEvents(ctx, transport, disposers) {
  let db, slot, read, write, unsubscribe;
  let queued = false;
  let failed = false;
  let batch = 1;
  const owner = { transport, mark };

  function stop() {
    if (slot?.owner !== owner) return;
    slot.owner = undefined;
    try { unsubscribe?.(); } catch { /* The owning fiber may already be gone. */ }
    // Leave the caller's transaction alone. Try once after the current turn,
    // then only on a new handshake. Any remaining triggers are inert.
    if (db.isOpen && db.isTransaction) setImmediate(detach, db, slot);
    else detach(db, slot);
  }

  async function unavailable() {
    if (slot.owner !== owner) return;
    stop();
    try { await transport.notify('ondra.status.unavailable', {}); } catch { /* disconnected */ }
  }

  // This callback runs inside the original statement. Only the small marker
  // participates in SQLite rollback. A missing or unwritable marker must
  // never turn a valid memory, emotion or relationship change into an error.
  function mark(topic) {
    if (failed) return;
    try {
      if (!queued) {
        queued = true;
        queueMicrotask(flush);
      }
      write.run(topic, batch);
    } catch {
      failed = true;
      // Do not call the transport or detach triggers on the SQL call stack.
      Promise.resolve().then(unavailable);
    }
  }

  async function flush() {
    queued = false;
    if (slot.owner !== owner || failed) return;
    try {
      if (db.isTransaction) return unavailable();
      // The store commits synchronously. A read-only flush leaves changes()
      // and last_insert_rowid() as the caller left them.
      const changed = read.all(batch++).map(row => row.topic).filter(t => allowed.has(t));
      if (changed.length) await transport.notify('ondra.status.changed', { changed });
    } catch {
      await unavailable();
    }
  }

  try {
    db = ctx.get('ondra-store-sqlite')?.db;
    if (!db?.isOpen || db.isTransaction !== false || typeof transport?.notify !== 'function') return false;
    slot = dispatcher(db);
    if (!slot) return false;
    if (slot.owner) return slot.owner.transport === transport;
    detach(db, slot);
    slot.owner = owner;
    slot.cleanup = [];
    db.exec('CREATE TEMP TABLE ondra_status_pending(topic TEXT PRIMARY KEY, batch INTEGER NOT NULL) WITHOUT ROWID');
    slot.cleanup.push('DROP TABLE IF EXISTS temp.ondra_status_pending');
    write = db.prepare(`INSERT INTO temp.ondra_status_pending VALUES (?, ?)
      ON CONFLICT(topic) DO UPDATE SET batch = excluded.batch
      WHERE batch <> excluded.batch`);
    read = db.prepare('SELECT topic FROM temp.ondra_status_pending WHERE batch = ?');
    for (const [table, topic] of topics) {
      for (const action of ['INSERT', 'UPDATE', 'DELETE']) {
        const name = `ondra_status_${table}_${action}`;
        db.exec(`CREATE TEMP TRIGGER ${name} AFTER ${action} ON main.${table}
          BEGIN SELECT ondra_status_mark('${topic}'); END;`);
        slot.cleanup.push(`DROP TRIGGER IF EXISTS temp.${name}`);
      }
      // SQLite validates the trigger body when compiling its caller. Check
      // authorization now without actually executing any application writes.
      db.prepare(`EXPLAIN INSERT INTO main.${table} DEFAULT VALUES`);
      db.prepare(`EXPLAIN UPDATE main.${table} SET rowid = rowid`);
      db.prepare(`EXPLAIN DELETE FROM main.${table}`);
    }
    unsubscribe = ctx.on?.('internal/service', (name, service) => {
      if (name === 'ondra-store-sqlite' && service?.db !== db) void unavailable();
    });
    disposers.push(stop);
    return true;
  } catch {
    // Drop only objects owned by this attempt. Older or incomplete profiles
    // use file notifications without compromising the chat handshake.
    stop();
    return false;
  }
}
