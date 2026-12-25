import assert from 'node:assert/strict'
import { apply as graph } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/index.js'
import { apply as pool } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-pool/lib/index.js'
import { apply as humanlike } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-humanlike/lib/index.js'
import { apply as recognition } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recognition/lib/index.js'
import { apply as decay } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-decay/lib/index.js'
import { apply as recall } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/index.js'
import { apply as ledger } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-inject-dedupe/lib/index.js'
import { Injection } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/service.js'
import { completeConfig as injectConfig } from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/settings.js'

export function conversation({ctx,log,now},graphOptions={},recallOptions={}) {
  ctx.inject=(keys,fn)=>{ if(keys.every(key=>ctx.get(key))) return fn(ctx) }
  graph(ctx,graphOptions)
  for(const install of [pool,humanlike,recognition,decay]) install(ctx,{})
  recall(ctx,recallOptions)
  const sources=Object.fromEntries(['prospective','audit','core','recall','humanlike','decay','pool']
    .map(name=>[name,()=>ctx.get('ondra-memory-'+name)]))
  ctx.provide('ondra-prompt-inject',new Injection({sources,log,now,settings:injectConfig({})}))
  ledger(ctx,{})
}

export function sendBatch(h,query,opts={}) {
  const ledger=h.ctx.get('ondra-inject-dedupe')
  const batch=ledger.begin({query,at:h.now(),conversationId:'room',...opts})
  assert.equal(ledger.commit(batch.batchId,batch.conversationId).ok,true)
  return batch
}

export const send=(h,query,opts)=>sendBatch(h,query,opts).text
