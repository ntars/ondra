import { execFileSync } from 'node:child_process';
import { copyFileSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

// Change only the staged SDK. Reuse its JSON-RPC session and shutdown hooks.
// Do not append UI notifications to persisted chat history.
export function prepareAndroidStatus(root) {
  const lib = join(root, 'node_modules', '@deepseek-ai', 'dsh-sdk-jsonrpc-server', 'lib');
  const file = join(lib, 'index.js');
  const source = readFileSync(file, 'utf8');
  const marker = 'return { capabilities: { identifiedTurns: true,';
  const start = source.indexOf('async initialize(params)');
  if (start < 0 || source.indexOf(marker) < start ||
      source.split(marker).length !== 2 || source.includes('installStatusEvents')) {
    throw new Error('Check Android status event compatibility after the DSH update');
  }
  const module = join(lib, 'ondra-status.mjs');
  copyFileSync(new URL('./notify.mjs', import.meta.url), module);
  // An optional observer must not become a prerequisite for starting chat.
  const init = `let ondraPersonaId;
    if (params.capabilities?.ondraPersona === true) {
      const stats = this.ctx.get('ondra-persona-core')?.stats();
      ondraPersonaId = stats?.available && stats.skillPresent ? stats.personaId : null;
    }
    let ondraStatusEvents = false;
    if (params.capabilities?.ondraStatusEvents === true) {
      try {
        const { installStatusEvents } = await import('./ondra-status.mjs');
        if (!this.shuttingDown) {
          ondraStatusEvents = installStatusEvents(this.ctx, this.transport, this.disposers);
        }
      } catch { /* Android will use file notifications. */ }
    }
    ${marker} ondraStatusEvents, ...(ondraPersonaId === undefined ? {} : { ondraPersonaId }),`;
  writeFileSync(file, source.replace(marker, () => init));
  for (const entry of [module, file]) execFileSync(process.execPath, ['--check', entry]);
}
