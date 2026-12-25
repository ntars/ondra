import assert from 'node:assert/strict'
import { test } from 'node:test'
import { pipeline } from './support/memory_pipeline.mjs'
import { apply as prospective } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/index.js'
import { apply as gap } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-drive-gap/lib/index.js'
import { apply as dedupe } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-dedupe/lib/index.js'

function setup({ctx}) {
  prospective(ctx,{})
  gap(ctx,{})
}
const services = h => ({
  plans:h.ctx.get('ondra-memory-prospective'),
  gaps:h.ctx.get('ondra-drive-gap'),
})
test('从原话到承诺、待办和没答上的问题，切换和重启后各自续接，同文不串号', async t => {
  const h = pipeline(t, {setup, batchSize:12, complete:() => ({facts:[]})})
  const {plans, gaps} = services(h)
  const promise = '我答应下周整理书单'
  const raw = await h.say(promise)
  const a = plans.listOpen()[0].promise
  assert.equal(h.core.getFact(a.factId).sourceRawId,raw.rawId)
  assert.equal(h.core.getFact(a.factId).evidence[0].rawId,raw.rawId)
  const todo = plans.addTodo('给小禾带花',h.now())
  plans.addTodo('只在试演中',h.now(),{rehearsal:true})
  const question = gaps.open({text:'白榆湾的潮汐时间还没查到',source:'model-unsure'}, h.now())
  assert.ok(question.created)
  h.select('bob')
  assert.equal(plans.promiseOf(a.id),undefined)
  assert.equal(plans.todoOf(todo.id),undefined)
  assert.deepEqual(plans.listTodos(),[])
  assert.deepEqual(plans.listRehearsalDrafts(),[])
  assert.equal(plans.markReminded(a.id),0)
  assert.deepEqual(gaps.list(),[])
  assert.equal(gaps.get(question.gap.id),undefined)
  await h.say(promise)
  const b = plans.listOpen()[0].promise
  assert.notEqual(a.id,b.id)
  plans.addTodo('去取小提琴',h.now())
  gaps.open({text:'下周的新曲子不熟悉',source:'model-unsure'},h.now())
  h.select('alice')
  assert.equal(plans.listRehearsalDrafts().length,1)
  h.boot()
  const again = services(h)
  assert.deepEqual(again.plans.listOpen().map(r=>r.promise.id),[a.id])
  assert.deepEqual(again.plans.listTodos().map(r=>r.text),['给小禾带花'])
  assert.deepEqual(again.gaps.list().map(g=>g.id),[question.gap.id])
  h.core.forget(a.factId,'忘了这件事',{confirm:'forget'})
  assert.deepEqual(again.plans.listOpen(),[])
  h.select('bob')
  assert.equal(again.plans.listOpen()[0].promise.id,b.id)
  assert.equal(again.gaps.list().length,1)
})

test('五个独立内核在同一毫秒收发相同的话，各自留下原话、约定、待办和问题', async t => {
  const h = pipeline(t, {batchSize:12, complete:() => ({facts:[]}), setup(host) {
    setup(host)
    dedupe(host.ctx,{})
  }})
  const text = '我答应你明天把读书笔记发给你'
  const ids = new Map()
  for (const owner of ['alice','bob','cedar','daisy','elm']) {
    h.select(owner)
    // 每个角色都从第一轮开始，与桌面分进程共用一个库的情况一致。
    h.boot()
    const {plans,gaps} = services(h)
    const raw = await h.say(text,'好，等你发。','room',0)
    assert.ok(raw.rawId,h.warnings.join('\n'))
    const promise = plans.listOpen()[0].promise
    assert.equal(promise.sourceRawId,raw.rawId)
    const todo = plans.addTodo('给小禾带花',h.now())
    const question = gaps.open({text:'白榆湾的潮汐时间还没查到',source:'model-unsure'},h.now())
    assert.ok(question.created,h.warnings.join('\n'))
    const decision = h.ctx.get('ondra-memory-dedupe').settle({text,at:h.now(),subject:'user',category:'promise'})
    assert.ok(decision.logged,h.warnings.join('\n'))
    ids.set(owner,{raw:raw.rawId, promise:promise.id, todo:todo.id, gap:question.gap.id})
  }
  assert.equal(h.db.prepare('select count(*) n from memory_raw').get().n,10)
  for (const [owner,own] of ids) {
    h.select(owner)
    h.boot()
    const {plans,gaps} = services(h)
    assert.deepEqual(plans.listOpen().map(p=>p.promise.id),[own.promise])
    assert.deepEqual(plans.listTodos().map(p=>p.id),[own.todo])
    assert.deepEqual(gaps.list().map(p=>p.id),[own.gap])
    for (const [other,row] of ids) assert.equal(h.core.getRaw(row.raw)?.text,owner===other ? text : undefined)
  }
})

test('旧承诺跟随绑定事实，无法确认的多角色待办和提问只保留在库内', async t => {
  const h = pipeline(t, {setup, complete:() => ({facts:[]})})
  await h.say('我答应下周整理书单')
  const {plans,gaps} = services(h)
  const id = plans.listOpen()[0].promise.id
  plans.addTodo('带花',h.now())
  gaps.open({text:'旧问题还没有解决',source:'model-unsure'},h.now())
  h.select('bob')
  await h.say('今天学了琴')
  h.db.exec('UPDATE memory_promise SET owner_key=NULL; UPDATE working_todo SET owner_key=NULL; UPDATE drive_gap SET owner_key=NULL;')
  h.boot()
  const after = services(h)
  assert.deepEqual(after.plans.listOpen(),[])
  h.select('alice')
  assert.equal(after.plans.listOpen()[0].promise.id,id)
  assert.equal(after.plans.listTodos().length,0)
  assert.equal(after.gaps.list().length,0)
  for (const name of ['working_todo','drive_gap']) {
    assert.equal(h.db.prepare('SELECT owner_key FROM '+name).get().owner_key,'@unclaimed')
  }
})
