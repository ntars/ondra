// Run with the directory containing the native build for the test platform.
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const { join, resolve } = require('node:path');
const { test } = require('node:test');
const { Worker } = require('node:worker_threads');

const binding = resolve(process.argv[2], 'index.cjs');
const { alias, publish } = require(binding);

test('concurrent writers cannot overwrite an existing session', async (t) => {
  const root = await fs.mkdtemp(join(process.cwd(), 'ondra-test-'));
  t.after(() => fs.rm(root, { recursive: true, force: true }));
  const target = join(root, '一段对话.jsonl');
  const contenders = ['first', 'second'];
  await Promise.all(contenders.map(name => fs.writeFile(join(root, name), name)));
  function attempt(name) {
    return new Promise((done, reject) => {
      const worker = new Worker(`
        const { workerData: w, parentPort } = require('node:worker_threads');
        require(w.binding).publish(w.from, w.target)
          .then(() => parentPort.postMessage('ok'), err => parentPort.postMessage(err.code));
      `, { eval: true, workerData: { binding, from: join(root, name), target } });
      worker.once('message', done);
      worker.once('error', reject);
    });
  }
  const results = await Promise.all(contenders.map(attempt));
  assert.deepEqual([...results].sort(), ['EEXIST', 'ok']);
  const winner = contenders[results.indexOf('ok')];
  const loser = contenders[results.indexOf('EEXIST')];
  assert.equal(await fs.readFile(target, 'utf8'), winner);
  assert.equal(await fs.readFile(join(root, loser), 'utf8'), loser);
  await assert.rejects(publish(join(root, 'missing'), target), { code: 'ENOENT' });
  await assert.rejects(publish(target + '\0extra', target), { code: 'EINVAL' });
});

test('immutable attachments preserve their source and a colliding target', async (t) => {
  const root = await fs.mkdtemp(join(process.cwd(), 'ondra-test-'));
  t.after(() => fs.rm(root, { recursive: true, force: true }));
  const a = join(root, 'a');
  const b = join(root, 'b');
  await fs.writeFile(a, 'original', { mode: 0o400 });
  await alias(a, b);
  assert.equal(await fs.readFile(a, 'utf8'), 'original');
  assert.equal(await fs.readFile(b, 'utf8'), 'original');
  await fs.writeFile(join(root, 'c'), 'different');
  await assert.rejects(alias(join(root, 'c'), b), { code: 'EEXIST' });
  assert.equal(await fs.readFile(b, 'utf8'), 'original');
  assert.deepEqual((await fs.readdir(root)).sort(), ['a', 'b', 'c']);
});
