'use strict';
const { copyFile, mkdtemp, open, rm } = require('node:fs/promises');
const { dirname, join } = require('node:path');
const { getSystemErrorName } = require('node:util');
const move = require('./publish.node');

// Only staged files may be consumed. Never check existence then rename:
// two writers racing to publish a new session must not overwrite one another.
async function publish(source, target) {
  const errno = move(source, target);
  if (errno) {
    const code = getSystemErrorName(-errno);
    throw Object.assign(new Error(`${code}: cannot publish ${target}`), {
      code, errno: -errno, syscall: 'renameat2', path: source, dest: target,
    });
  }
}

// Attachment aliases retain the original, including when a later digest
// check detects a collision. A partial copy is never visible at the target.
async function alias(source, target) {
  const dir = await mkdtemp(join(dirname(target), '.ondra-stage-'));
  try {
    const file = join(dir, 'object');
    await copyFile(source, file);
    const handle = await open(file, 'r');
    try { await handle.sync(); } finally { await handle.close(); }
    await publish(file, target);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
}

exports.publish = publish;
exports.alias = alias;
