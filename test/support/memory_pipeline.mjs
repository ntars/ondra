import assert from 'node:assert/strict'
import { DatabaseSync } from 'node:sqlite'
import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { SqliteStore } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-store-sqlite/lib/port.js'
import { MemoryRepository } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/repository.js'
import { completeConfig as memorySettings } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/settings.js'
import { MemoryExtractor } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-extract/lib/service.js'
import { completeConfig as extractSettings } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-extract/lib/settings.js'
import { DedupeRepository } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-dedupe/lib/service.js'
import { completeConfig as dedupeSettings } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-dedupe/lib/settings.js'
import { apply as intake } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-intake/lib/index.js'

export function pipeline(t, {batchSize = 2, direct = false, extractOptions, memoryOptions, intakeOptions, complete, setup} = {}) {
  const root = mkdtempSync(join(tmpdir(), 'ondra-pipeline-'))
  const db = new DatabaseSync(':memory:')
  const store = new SqliteStore(db, ':memory:', ':memory:', {}, true)
  t.after(() => {
    store.close()
    rmSync(root, {recursive:true, force:true})
  })
  const requests = [], warnings = []
  const log = {info() {}, warn(...args) {warnings.push(args.join(' '))}}
  let active = 'alice', at = Date.now(), seq = 0
  const now = () => at
  const state = {store, db, requests, warnings, root, select(role) {active = role}, now}
  function boot() {
    const services = new Map()
    const ctx = {
      get: key => services.get(key), logger: () => log, effect: fn => fn(), on: () => () => {},
      provide(key, value) { services.set(key, value); return () => services.delete(key) },
    }
    const core = new MemoryRepository(store, memorySettings(memoryOptions ?? {}), log, now, {
      activePersona:() => active, poolOf:() => ctx.get('ondra-memory-pool'),
      pinned:id => ctx.get('ondra-memory-audit')?.isPinned?.(id) === true,
    })
    assert.deepEqual(core.ensure(), [])
    const gateway = {available:true, async complete(input) {
      requests.push(input)
      const answer = await complete(input, requests.length)
      if (answer?.finishKind && typeof answer.text === 'string') return answer
      return {text:typeof answer === 'string' ? answer : JSON.stringify(answer)}
    }}
    const extract = new MemoryExtractor({
      core:() => core, settings:extractSettings(extractOptions ?? {}), log, now, gateway:() => gateway,
    })
    const dedupe = new DedupeRepository(core, dedupeSettings({}), log, now)
    ctx.provide('ondra-store-sqlite', store)
    ctx.provide('ondra-memory-core', core)
    ctx.provide('ondra-memory-extract', extract)
    if (!direct) ctx.provide('ondra-memory-dedupe', dedupe)
    ctx.provide('ondra-path-layout', {fileIn:(_, name) => join(root, name)})
    setup?.({ctx, store, core, log, now})
    intake(ctx, {batchSize, ...intakeOptions})
    Object.assign(state, {ctx, core, extract, dedupe, intake:ctx.get('ondra-memory-intake')})
  }
  boot()
  state.boot = boot
  state.say = (text, reply, sessionId='room', elapsed=5000) => {
    at += elapsed
    return state.intake.ingest({
      turnId:'t' + (++seq), at, historyOwner:{personaId:active, sessionId},
      lines:[{role:'user', text}, ...(reply ? [{role:'assistant',text:reply}] : [])],
    }, elapsed)
  }
  return state
}

export function candidate(text, quote, messageIndex = 0, options = {}) {
  return {
    text, subject:'user', category:'event', kind:'episode',
    evidence:[{quote, messageIndex, source:'USER'}], ...options,
  }
}
