import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

// Only adapt the Android staging directory. Never patch node:fs globally:
// a plugin using a normal hard link may need completely different semantics.
export function prepareAndroidStorage(root) {
  function replaceOnce(file, pattern, replacement) {
    const path = join(root, 'node_modules', '@deepseek-ai', file);
    const source = readFileSync(path, 'utf8');
    if ([...source.matchAll(pattern)].length !== 1) {
      throw new Error(`Check Android storage compatibility after the DSH update: ${file}`);
    }
    writeFileSync(path, source.replace(pattern, replacement));
  }

  // The JSONL and local FS backends pass synced temporaries to link() and
  // tolerate their disappearance. Attachments must preserve both file names.
  const session = 'dsh-session-persistence-jsonl/lib';
  for (const [file, method] of [
    [`${session}/index.js`, 'publish'],
    ['dsh-fs-local/lib/index.js', 'publish'],
    ['dsh-attachment-local/lib/index.js', 'alias'],
  ]) {
    replaceOnce(file,
      /^(import \{ [^}\n]*?)\blink, (.*? \} from ["']node:fs\/promises["'];)/gm,
      `$1$2\nimport { ${method} as link } from "ondra-android-fs/index.cjs";`);
  }
  replaceOnce(`${session}/worker.cjs`, /\blink: node_fs_promises\.link,/g,
    'link: require("ondra-android-fs/index.cjs").publish,');
  // Android supports flock(2) through the bundled system.node binding.
  replaceOnce('node-addon-system/lib/flock.js',
    /platform !== 'linux' && platform !== 'darwin'\)/g,
    "platform !== 'linux' && platform !== 'darwin' && platform !== 'android')");
}
