import assert from 'node:assert/strict'
import { test } from 'node:test'
import { pipeline, candidate } from './support/memory_pipeline.mjs'
import { apply as clock } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-clock/lib/index.js'
import { ProactiveGate } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-proactive-gate/lib/service.js'
import { completeConfig as gateSettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-proactive-gate/lib/settings.js'
import { apply as prospective, TABLE_PROMISE_SPEC, TABLE_TODO_SPEC } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-prospective/lib/index.js'
import { RelationshipService, DEFAULT_CONFIG } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-relationship/lib/index.js'

const open = (quote, messageIndex = 0, fields = {}) => ({action:'open', quote, messageIndex, ...fields})
const event = (action, quote, ref = 'P1', messageIndex = 0) => ({action, ref, messageIndex, quote})
const photo = '我答应你明天把拍好的照片发给你'
const sent = '昨天答应你的照片已经发给你了'
const important = '这对我很重要，我答应明天陪你去医院复诊'

function setup(t, options = {}) {
  let seq = 0, at = Date.parse('2026-12-16T10:00:00+08:00')
  const answers = []
  const h = pipeline(t, {
    batchSize:1,
    complete:async input => {
      const answer = answers.shift()
      if (typeof answer === 'function') return answer(input)
      return {facts:[], promises:answer ?? []}
    },
    setup({ctx,store,log,core}) {
      const relationship = new RelationshipService({store,log,settings:DEFAULT_CONFIG,now:()=>at,activePersona:()=>core.ownerKey})
      assert.ok(relationship.ensure())
      ctx.provide('ondra-relationship',relationship)
      clock(ctx,{timeZone:options.timeZone ?? 'Asia/Shanghai'})
      options.beforePlans?.({store,core,relationship,at})
      prospective(ctx,{})
    }, ...options,
  })
  const plans = () => h.ctx.get('ondra-memory-prospective')
  const rel = () => h.ctx.get('ondra-relationship')
  const points = () => Math.round(rel().read().trust * 10000) / 100
  const say = async (text, proposals, reply = '好', opts = {}) => {
    at += opts.elapsed ?? 5000
    const owner = {personaId:h.core.ownerKey,sessionId:opts.room ?? 'main'}
    const messageId = opts.id ?? 'u-' + (++seq)
    const exchange = {...owner,messageId}
    if (proposals !== undefined) answers.push(proposals)
    if (!opts.aborted) rel().recordExchange(owner.personaId,JSON.stringify([owner.sessionId,messageId]),false,at,text.length)
    const result = await h.intake.ingest({turnId:owner.sessionId+'#'+messageId,at,historyOwner:owner,
      exchange:opts.aborted ? undefined : exchange,noPromises:opts.aborted,rehearsal:opts.rehearsal,
      lines:[{role:'user',text},{role:'assistant',text:reply}]},opts.elapsed ?? 5000)
    if (!opts.allowFailure) assert.notEqual(result.reason,'extract-failed',h.warnings.join('\n'))
    return result
  }
  return {h, say, plans, rel, points, at:()=>at}
}

test('计划、预测、客套和第三方的约定不占清单，错误的模型提议也不能加分或发提醒', async t => {
  const {h,say,plans,points,at} = setup(t)
  const cases = [
    ['我明天会去上班','去上班'], ['明天我会去上班','去上班'], ['明天我会很忙','很忙'],
    ['今晚我一定早点睡','早点睡'], ['明天我一定早点睡','早点睡'],
    ['我保证明天会下雨','下雨'], ['下次我请你吃饭','请你吃饭'],
    ['我答应我妈明天去买菜','去买菜'], ['我答应同事明天帮他搬家','帮他搬家'],
    ['我答应你明天发照片，但我现在又不想发了','发照片'],
    ['我答应你明天发照片才怪','发照片'], ['如果明天我有空就帮你搬家','帮你搬家'],
    ['我想明天请你吃饭','请你吃饭'], ['我计划明天陪你去逛逛','陪你去逛逛'],
    ['明天我请你吃饭吧','请你吃饭'], ['我向你保证明天会发生奇迹','发生奇迹'],
    ['我答应小陈明天给你发邮件','给你发邮件'], ['明天我会和你一样去上班','和你一样去上班'],
    ['我明天会给你妈发照片','给你妈发照片'],
  ]
  for (const [text,task] of cases) {
    await say(text, input => {
      assert.doesNotMatch(input.messages[0].content,/^P\d+ /m)
      return {facts:[candidate(text,text,0,{category:'promise'})],promises:[
        open(text,0,{mode:'direct',task,party:'user',recipient:'self',confirmed:true}),
        open(text,0,{mode:'joint',task,accepted:{messageIndex:1,quote:'好'}}),
        open(text,0,{mode:'request',task,accepted:{messageIndex:1,quote:'好'}}),
      ]}
    })
    assert.equal(plans().stats().promises.total,0,text)
  }
  await say('我去买菜了',[event('kept','我去买菜了')])
  await say('我答应你明天发照片。算了，不发了。',[open('我答应你明天发照片')])
  await say('我忘了去上班',[event('missed','我忘了去上班')])
  assert.equal(points(),5)
  assert.equal(h.db.prepare('select count(*) as n from relationship_promise').get().n,0)
  assert.equal(h.db.prepare("select count(*) as n from memory_fact where category='promise'").get().n,0)
  assert.deepEqual(plans().dueForReminder(at()+86400000),[])
  assert.deepEqual(plans().dueDeadlines(at()+86400000),[])
  assert.equal(h.requests.length,cases.length+3)
})

test('普通计划可以形成经历，连续二十个计划不挤掉真正的承诺，提醒请求仍归待办', async t => {
  const {h,say,plans} = setup(t)
  const plan = '明天我会去上班'
  await say(plan,() => ({facts:[candidate('用户明天会去上班',plan,0,{purpose:'episode'})]}))
  const fact = h.db.prepare('select category,kind,text from memory_fact').get()
  assert.equal(fact?.category,'event')
  assert.equal(fact.kind,'episode')
  assert.match(fact.text,/上班/)
  for (let i=1;i<=20;i++) await say('明天我会去第'+i+'家门店上班',[])
  await say('明天提醒我拿快递',[])
  await say(photo,[])
  assert.deepEqual(plans().listTodos().map(x=>x.text),['明天提醒我拿快递'])
  assert.deepEqual(plans().listOpen().map(x=>x.promise.text),[photo])
  assert.equal(h.db.prepare('select count(*) as n from memory_promise').get().n,1)
  assert.equal(plans().stats().issues.filter(x=>x.code==='promise-full').length,0)
})

test('定向交付须有原句动作，事件节点不设假闹钟，伪造对象或改写节点无效', async t => {
  const {h,say,plans,points,at} = setup(t)
  const eventText = '等我考完试，我就带你去看海'
  const direct = '你知道吗，明天我把参赛原片发给你'
  const task = '带你去看海'
  await say(eventText,[open(eventText,0,{task,trigger:'等我毕业'})])
  await say(direct,[open(direct,0,{task:'把奖杯交给你'})])
  await say('下次我请你吃饭',[open('下次我请你吃饭',0,{trigger:'下次',task:'请你吃饭'})])
  assert.deepEqual(plans().listOpen(),[])
  await say(eventText,[open(eventText,0,{mode:'direct',task,trigger:'等我考完试',dueAt:at(),party:'self'})])
  const p = plans().listOpen()[0].promise
  assert.equal(p.dueAt,0)
  assert.equal(p.party,'user')
  assert.equal(p.history[0].recipient,'self')
  assert.deepEqual(plans().dueDeadlines(at()+86400000),[])
  h.boot()
  await say('我考完试了',[event('kept','我考完试了')])
  assert.equal(plans().promiseOf(p.id).state,'open')
  await say('已经带你去看海了',[event('kept','已经带你去看海了')])
  assert.equal(points(),7)
  await say(direct,[open(direct,0,{mode:'direct',task:'把参赛原片发给你'})])
  assert.deepEqual(plans().dueDeadlines(at()+86400000).map(x=>x.promise.text),[direct])
})

test('角色请求与用户接受分处两批，重启可核验两句原话，只有承诺人能兑现一次', async t => {
  const {h,say,plans,points} = setup(t)
  const ask = '明天下午三点能把参赛原片发给我吗？', yes = '行，交给我'
  await say('我拍了些参赛原片',[],ask)
  h.boot()
  const accepted = await say(yes,input => {
    const text = input.messages[0].content
    const index = +text.match(/紧邻上句.*?\[(\d+)\] SELF/u)[1]
    return {facts:[],promises:[open(ask,index,{mode:'request',task:'把参赛原片发给我',
      accepted:{messageIndex:0,quote:yes},party:'shared',score:50})]}
  })
  const [p] = plans().listOpen().map(x=>x.promise)
  assert.equal(p.party,'user')
  assert.equal(p.history[0].basis,'request')
  assert.equal(p.history[0].recipient,'self')
  assert.equal(p.history[0].accepted,accepted.rawId)
  assert.deepEqual(h.core.getFact(p.factId).evidence.map(e=>[e.source,e.quote]),[['SELF',ask],['USER',yes]])
  assert.equal(p.dueAt,Date.parse('2026-12-17T15:00:00+08:00'))
  assert.equal(plans().dueDeadlines(p.dueAt).length,1)
  h.boot()
  const sent = '参赛原片我已经发给你了'
  await say('我来啦',[event('kept',sent,'P1',1)],sent)
  assert.equal(plans().promiseOf(p.id).state,'open')
  await say(sent,[event('kept',sent)])
  await say(sent,[event('kept',sent)])
  assert.equal(plans().promiseOf(p.id).state,'kept')
  assert.equal(points(),7)
  assert.equal(h.db.prepare('select count(*) as n from relationship_promise').get().n,1)
})

test('同样是早点睡，明确接下对方的请求才成立，不能把接受这句话同时当成兑现', async t => {
  const {say,plans,points} = setup(t,{batchSize:2})
  const ask = '你能答应我今晚早点睡吗？', yes = '好，我答应你'
  await say('现在好困',undefined,ask)
  await say(yes,[open(ask,1,{mode:'request',task:'早点睡',accepted:{messageIndex:2,quote:yes}}),event('kept',yes,1,2)])
  const p = plans().listOpen()[0].promise
  assert.equal(p.party,'user')
  assert.equal(p.text,ask)
  assert.equal(points(),5)
  const done = '昨晚我照约定早点睡了'
  await say(done)
  await say('早呀',[event('kept',done)])
  assert.equal(plans().promiseOf(p.id).state,'kept')
  assert.equal(points(),7)
})

test('用户请求由角色接下，角色完成不奖励用户，同一份答复不重复建单', async t => {
  const {say,plans,points,h} = setup(t)
  const ask = '你能答应我明晚八点帮我选照片吗？', task='帮我选照片', yes='没问题'
  const propose = text=>open(ask,0,{mode:'request',task,accepted:{messageIndex:1,quote:text}})
  await say(ask,[propose(yes)],yes)
  const p = plans().listOpen()[0].promise
  assert.equal(p.party,'self')
  assert.equal(p.dueAt,Date.parse('2026-12-17T20:00:00+08:00'))
  assert.match(plans().statusForFact(p.factId),/你已答应/)
  const done = '照片我已经选好了'
  await say(done,[event('kept',done)])
  assert.equal(plans().promiseOf(p.id).state,'open')
  await say('选好了吗',[event('kept',done,'P1',1)],done)
  assert.equal(plans().promiseOf(p.id).state,'kept')
  assert.equal(points(),5)
  const full = '我答应你明晚帮你选照片'
  await say(ask,[propose(full),open(full,1)],full)
  assert.deepEqual(plans().listOpen().map(x=>x.promise.text),[full])
  assert.equal(h.db.prepare('select count(*) as n from relationship_promise').get().n,0)
})

test('只有相邻且真实同意的两句话才能订约，不能跨会话、排练、中断、撤回或换话题接续', async t => {
  const {say,plans,h} = setup(t)
  const ask = '你能答应我今晚早点睡吗？'
  const proposal = (index,answer,at=0) => open(ask,index,{mode:'request',task:'早点睡',
    accepted:{messageIndex:at,quote:answer}})
  for (const answer of ['好像不行','没空','我想想','好，但是我办不到','我不答应','好吧，尽量','好，我再想想']) {
    await say(ask,[proposal(0,answer,1)],answer)
  }
  for (const [q,task] of [['明天你能提醒我买菜吗？','提醒我买菜'],['明天我会去上班，你能记住吗？','去上班']]) {
    await say(q,[open(q,0,{mode:'request',task,accepted:{messageIndex:1,quote:'好'}})])
  }
  await say(photo,()=>({facts:[candidate(photo,photo,0,{category:'promise'})],promises:[open(photo)]}),'好',{aborted:true})
  assert.equal(h.db.prepare("select count(*) as n from memory_fact where category='promise'").get().n,0)
  assert.deepEqual(plans().listOpen(),[])
  for (const opts of [{room:'other'},{rehearsal:true},{aborted:true},{late:true},{withdraw:true},{change:true}]) {
    await say('那怎么办',[],ask,opts)
    if (opts.change) await say('还有什么新鲜事',[],'我最近在画画')
    if (opts.withdraw) {
      const last = h.db.prepare("select id from memory_raw where text=? order by created_at desc limit 1").get(ask)
      h.db.prepare('update memory_raw set redacted=1 where id=?').run(last.id)
    }
    await say('好，我答应你',input=>{
      assert.doesNotMatch(input.messages[0].content,/紧邻上句/)
      return {facts:[],promises:[proposal(2,'好，我答应你')]}
    },'好',{elapsed:opts.late ? 21*60_000 : 5000})
    assert.deepEqual(plans().listOpen(),[])
  }
})

test('旧版自动登记的第三方承诺和计划只保留原档，停用提醒和评分，真正的旧约定照常兑现', async t => {
  const {h,say,plans,points,at} = setup(t)
  const original = ['明天我会去上班','我答应我妈明天去买菜','我保证明天会下雨','下次我请你吃饭',photo]
  const saved = original.map((text,i)=>{
    const raw = h.core.appendTurn({role:'user',text,at:at()-1000,turnId:'old'+i,
      meta:{historyOwner:{personaId:h.core.ownerKey,sessionId:'main'}}})
    return plans().remember(text,{rawId:raw.id,at:raw.createdAt,dueAt:at()+86400000,timeWord:'明天'})
  })
  // 旧采集器只写了开场时间和原话编号，未记录依据。
  for (const p of saved) {
    const [{basis,...old}] = p.history
    h.db.prepare('update memory_promise set history=? where id=?').run(JSON.stringify([old]),p.id)
  }
  h.boot()
  assert.equal(h.db.prepare('select count(*) as n from memory_promise').get().n,5)
  for (const old of saved.slice(0,-1)) assert.equal(plans().statusForFact(old.factId),undefined)
  assert.deepEqual(plans().listOpen().map(x=>x.promise.text),[photo])
  assert.deepEqual(plans().dueForReminder(at()+86400000).map(x=>x.promise.text),[photo])
  assert.deepEqual(plans().dueDeadlines(at()+86400000).map(x=>x.promise.text),[photo])
  await say('我去买菜了',[event('kept','我去买菜了')])
  assert.equal(points(),5)
  await say(sent,[event('kept',sent)])
  assert.equal(points(),7)
})

test('新承诺在本批只登记一次，跨重启用本人原话兑现，重复提炼不再奖励', async t => {
  const {h,say,plans,points} = setup(t)
  const first = await say(photo,() => ({promises:[open(photo)],
    facts:[candidate('用户明天会发照片',photo,0,{category:'promise'})]}),'等你！',{id:'1'})
  const p = plans().listOpen()[0].promise
  assert.equal(p.sourceRawId,first.rawId)
  assert.equal(h.core.getFact(p.factId).text,photo)
  assert.equal(plans().stats().promises.total,1)
  assert.equal(h.db.prepare("SELECT count(*) AS n FROM memory_fact WHERE category='promise'").get().n,1)
  const before = points()
  h.boot()
  const last = await say(sent,[event('kept',sent)],'看到了',{id:'2'})
  const request = h.requests.at(-1)
  assert.match(request.system,/promises/)
  assert.ok(request.messages[0].content.includes('P1 ') && request.messages[0].content.includes(photo))
  assert.ok(!request.messages[0].content.includes(p.id))
  const closed = plans().promiseOf(p.id)
  assert.equal(closed.state,'kept')
  assert.deepEqual(closed.history.map(row => row.rawId),[first.rawId,last.rawId])
  assert.equal(points(),before+2)
  assert.equal(plans().dueForReminder(p.dueAt).length,0)
  h.boot()
  await say(photo,[open(photo)],'等你！',{id:'1'})
  await say(sent,[event('kept',sent)],'看到了',{id:'2'})
  assert.equal(points(),before+2)
  assert.equal(plans().listOpen().length,0)
  assert.equal(h.requests.length,4)
})

test('没有事件图谱时，带检索词的经历与兑现可以在同一批落库，重启也不重试', async t => {
  const {h,say,plans} = setup(t,{batchSize:2})
  const experience = '周末去参加了海风影展'
  await say(photo)
  await say('等我整理好',[])
  await say(sent)
  const result = await say(experience,()=>({
    facts:[candidate('用户参加了海风影展',experience,2,{purpose:'episode',cues:['摄影比赛','参赛']})],
    promises:[event('kept',sent)],
  }))
  assert.equal(result.facts,1)
  assert.equal(plans().stats().promises.kept,1)
  assert.equal(h.db.prepare('select count(*) as n from relationship_promise').get().n,1)
  h.boot()
  await say('换个话题')
  assert.equal(h.requests.length,2)
  assert.ok(h.core.listFacts().some(f=>f.text.includes('海风影展')))
})

test('产品时区解释具体钟点，改期保留原件，重申同一期限不重置提醒', async t => {
  const {plans,say,h,points} = setup(t)
  const text = '我答应你明天下午三点把白榆湾的照片发给你'
  await say(text,[open(text)])
  const [original] = plans().listOpen().map(x => x.promise)
  assert.equal(original.dueAt, Date.parse('2026-12-17T15:00:00+08:00'))
  plans().markReminded(original.id, original.dueAt)
  const move = '白榆湾的照片改到后天下午四点再发，咱们就这么定'
  const proposal = {...event('move',move),timeWord:'后天下午四点'}
  await say(move,[proposal])
  h.boot()
  const p = plans().promiseOf(original.id)
  assert.equal(p.dueAt,Date.parse('2026-12-18T16:00:00+08:00'))
  assert.equal(plans().movedTo(p),'后天下午四点')
  assert.equal(p.history[0].dueAt,original.dueAt)
  assert.equal(p.remindedAt,0)
  plans().markReminded(p.id,p.dueAt)
  await say(move,[proposal])
  assert.equal(plans().promiseOf(p.id).remindedAt,p.dueAt)
  assert.equal(points(),5)
})

test('角色明确答应用户的事可即时记，双方接受和同批兑现按实际原句编号核实', async t => {
  const {plans,say,h,points} = setup(t,{batchSize:3})
  const invite = '今晚七点一起看《日落之后》吧', yes = '好呀，七点一起看'
  const mine = '我答应你今晚整理好书单'
  const watched = '刚才那部《日落之后》咱们一起看完啦', sent = '书单我已经整理好了'
  await say(invite,undefined,yes)
  await say('帮我找几本书吗',undefined,mine)
  assert.deepEqual(plans().listOpen().map(x=>x.promise.party),['self'])
  await say(watched,[open(invite,0,{accepted:{messageIndex:1,quote:yes}}),open(mine,3),
    {action:'kept',openIndex:0,messageIndex:4,quote:watched},
    {action:'kept',openIndex:3,messageIndex:5,quote:sent}],sent)
  const joint = h.db.prepare("SELECT * FROM memory_promise WHERE party='shared'").get()
  assert.equal(joint.due_at,Date.parse('2026-12-16T19:00:00+08:00'))
  assert.equal(plans().stats().promises.kept,2)
  assert.equal(points(),7)
})

test('约好发给对方，模型只说已兑现不能用处理照片或发给别人领奖', async t => {
  const {h,say,plans} = setup(t)
  await say(photo,[open(photo)])
  const p = plans().listOpen()[0].promise
  for (const text of ['照片我删了','照片我已经修完了','我把照片发给小李了','我给同事发了照片',
    '照片已经发到工作群了','我发照片了。不是发给你，是工作群。','照片我改天再发好了']) {
    await say(text,[event('kept',text)],'照片我收到了')
    assert.equal(plans().promiseOf(p.id).state,'open',text)
    assert.equal(h.db.prepare('select count(*) as n from relationship_promise').get().n,0)
  }
  const delivered = '我给你发照片了'
  await say(delivered,[event('kept',delivered)])
  assert.equal(plans().promiseOf(p.id).state,'kept')
  assert.equal(h.db.prepare('select count(*) as n from relationship_promise').get().n,1)
})

test('口语换词核对双侧原词，回执可以消歧，不能代用户答应或证实完成', async t => {
  const {plans,say,points} = setup(t)
  await say(photo,[open(photo)])
  const paraphrase = '刚把那几张原片传过去了，你查收一下'
  for (const [text, extra] of [
    ['照片发给你了才怪',{}], ['照片明天一定发了',{}], ['明天一定把照片给你了',{}],
    ['我已经答应你了',{}], ['我都说好要发照片了',{}], ['我答应你会发照片的，别催了',{}],
    ['我去公园散步了',{same:['照片','原片']}], [paraphrase,{same:['文件','原片']}],
    ['我还没发照片',{same:['照片','照片']}], ['我下班了',{}],
    [sent,{openIndex:0}], [sent,{ref:'P5'}],
  ]) {
    await say(text,[{...event('kept',text),...extra}],'白榆湾的照片我收好了')
    assert.equal(points(),5,text)
  }
  await say(paraphrase,[{...event('kept',paraphrase),same:['照片','原片']}])
  assert.equal(points(),7)
  const key = '我答应你今晚把琴房钥匙还给你'
  await say(key,[open(key)])
  const returned = '那把开门用的东西已经放到你手里了'
  await say(returned,[event('kept',returned)],'我猜琴房钥匙已经收到了吧？')
  assert.equal(points(),7)
  await say(returned,[event('kept',returned)],'嗯，琴房钥匙我收好了')
  assert.equal(points(),9)
  assert.equal(plans().stats().promises.kept,2)
})

test('异地日历按当地日期推进，夏令时缺失和重复钟点均不擅选一个时刻', t => {
  const {plans} = setup(t,{timeZone:'America/New_York'})
  const spring = Date.parse('2026-03-07T23:50:00-05:00')
  const fall = Date.parse('2026-10-31T23:50:00-04:00')
  assert.equal(plans().dateOf('明天',spring).dueAt, Date.parse('2026-03-08T23:59:59.999-04:00'))
  assert.equal(plans().dateOf('明天',fall).dueAt, Date.parse('2026-11-01T23:59:59.999-05:00'))
  assert.equal(plans().dateOf('明天02:30',spring,true),undefined)
  assert.equal(plans().dateOf('明天01:30',fall,true),undefined)
  assert.equal(plans().dateOf('明天15:40',spring,true).dueAt,Date.parse('2026-03-08T15:40:00-04:00'))
  assert.equal(plans().dateOf('2026-12-19 14:00',fall,true).dueAt, Date.parse('2026-12-19T14:00:00-05:00'))
  assert.equal(plans().dateOf('下周二下午四点半',spring,true).dueAt, Date.parse('2026-03-10T16:30:00-04:00'))
})

test('桌面提醒只看有凭据的当前约定，日期和晚间分开，同期只提醒一次，转回原期限不再提醒', async t => {
  const {h,plans,say,points} = setup(t)
  const day = '我答应你明天发画稿', night = '我答应你明晚陪你散步'
  await say(day,[open(day)])
  await say(night,[open(night)])
  await say('明天提醒我拿快递',[])
  await say('我明天会去上班',[])
  await say('我会明天去买菜',[])
  await say('我答应你下次替你取书',[])
  const quiet = '我答应你明天带伞，不用提醒我'
  await say(quiet,[open(quiet)])
  assert.equal(plans().detect('我答应你认真一点').length,0)
  const now = hour => Date.parse('2026-12-17T00:00:00+08:00') + hour*3600000
  const visible = hour => plans().dueDeadlines(now(hour)).map(x=>x.promise.text)
  assert.deepEqual(visible(8),[])
  assert.deepEqual(visible(9),[day])
  assert.deepEqual(new Set(visible(18)),new Set([day,night]))
  assert.equal(plans().listTodos().length,1)
  const [current] = plans().dueDeadlines(now(10))
  const owner = h.core.ownerKey
  assert.equal(plans().verifyDeadline(current.deadline,'other',now(10)),undefined)
  h.select('bob')
  assert.deepEqual(visible(18),[])
  h.select('alice')
  const p = plans().verifyDeadline(current.deadline,owner,now(10))
  assert.equal(plans().markReminded(p.id,now(10),p),1)
  h.boot()
  assert.deepEqual(visible(18),[night])
  for (const when of ['后天','明天']) {
    const move = '画稿改到'+when+'发'
    await say(move, input => {
      const ref = input.messages[0].content.split('\n').find(s=>s.startsWith('P') && s.includes(day)).split(' ')[0]
      return {facts:[],promises:[{...event('move',move,ref),timeWord:when}]}
    })
    if (when === '后天') {
      assert.equal(plans().verifyDeadline(current.deadline,owner,now(10)),undefined)
      assert.equal(plans().markReminded(p.id,now(11),p),0)
      assert.deepEqual(visible(34),[day])
    }
  }
  assert.equal(plans().promiseOf(p.id).dueAt,p.dueAt)
  assert.deepEqual(visible(10),[])
  assert.equal(points(),5)
})

test('两份约定并存时，用户拒绝其中一份提醒立即生效，重启、提炼后仍能正常兑现', async t => {
  const {h,say,plans} = setup(t,{batchSize:4})
  const book = '我答应你明天下午三点帮你还书'
  const photos = '我答应你明天下午三点把照片发给你'
  await say(book)
  await say(photos)
  const at = Date.parse('2026-12-17T15:00:00+08:00')
  const ref = plans().dueDeadlines(at).find(p=>p.promise.text===photos).deadline
  const wake = () => h.db.prepare('select * from v_promise_deadlines').all()
  assert.equal(wake().length,2)
  await say('照片的事不用提醒我了')
  assert.equal(plans().verifyDeadline(ref,'alice',at),undefined)
  h.boot()
  await say('今天就聊到这里',[])
  h.boot()
  assert.deepEqual(plans().dueDeadlines(at).map(p=>p.promise.text),[book])
  assert.deepEqual(plans().dueForReminder(at).map(p=>p.promise.text),[book])
  // 桌面只需要唤醒还书的角色，不能从调度视图读到任何一份约定的原文。
  const deadline = plans().dueDeadlines(at)[0].promise
  assert.deepEqual(wake().map(row=>({...row})),[
    {owner_key:'alice', due_at:at, expires_at:Math.max(at + 60000, deadline.graceUntil)},
  ])
  assert.equal(plans().promiseOf(ref.id).remindedAt,0)
  assert.equal(plans().promiseOf(ref.id).state,'open')
  assert.equal(h.db.prepare('select count(*) as n from relationship_promise').get().n,0)
  await say(sent,input=>{
    const ref = input.messages[0].content.split('\n').find(s=>s.startsWith('P') && s.includes(photos)).split(' ')[0]
    return {facts:[],promises:[event('kept',sent,ref)]}
  },'收到',{elapsed:86400000})
  assert.equal(plans().promiseOf(ref.id).state,'kept')
  assert.equal(h.db.prepare('select count(*) as n from relationship_promise').get().n,1)
})

test('到期前的进度和提醒偏好不能变成失约或改期，即使到期后才提炼且模型给错了操作', async t => {
  for (const [action,text] of [
    ['missed','我没发照片，明天下午再发'], ['missed','我没完成照片的整理'],
    ['move','我把照片改成蓝色了'], ['cancel','照片不用提醒我了'],
  ]) {
    const {h,say,plans,at} = setup(t,{batchSize:12})
    const pledge = '这对我很重要，我答应你明天下午三点把照片发给你'
    await say(pledge,[open(pledge,0,{important:'这对我很重要'})],'好',{elapsed:3600000})
    const [{promise:p}] = plans().listOpen()
    assert.ok(p.history.some(step=>step.important))
    await say(text)
    h.boot()
    const expected = action === 'cancel' ? [] : [p.id]
    const due = time => plans().dueDeadlines(time).map(item=>item.promise.id)
    assert.deepEqual(due(p.dueAt),expected,text)
    await say('接着聊吧',[event(action,text)],'好',{elapsed:p.dueAt-at()+60000})
    assert.equal(h.requests.length,2)
    assert.equal(plans().promiseOf(p.id).state,'open',text)
    assert.equal(plans().promiseOf(p.id).dueAt,p.dueAt)
    assert.deepEqual(due(at()),expected,text)
    assert.equal(h.db.prepare('select count(*) as n from relationship_promise').get().n,0)
  }
})

test('还没满一批时，改期、取消、明确交付先挡住旧提醒，不替模型结算或另开请求', async t => {
  for (const [action,text] of [['move','照片改到后天发'],['cancel','我们取消发照片的约定吧'],['kept',sent]]) {
    const {h,say,plans} = setup(t,{batchSize:12})
    await say(photo)
    const at = Date.parse('2026-12-17T15:00:00+08:00')
    const [{deadline}] = plans().dueDeadlines(at)
    await say('我看了照片。朋友说「不用提醒我了」。')
    await say('不用取消照片的约定')
    await say('照片的事情不用提醒我了',undefined,'好',{room:'another'})
    assert.ok(plans().verifyDeadline(deadline,'alice',at))
    await say(text)
    h.boot()
    assert.equal(h.requests.length,0)
    assert.equal(plans().promiseOf(deadline.id).state,'open')
    assert.equal(plans().verifyDeadline(deadline,'alice',at),undefined,action)
    assert.equal(plans().dueForReminder(at).length,0)
    const proposal = {...event(action,text,'P1',6),...(action==='move' && {timeWord:'后天'})}
    await say('接着聊吧',[proposal],'好',{elapsed:3600000})
    const current = plans().promiseOf(deadline.id)
    if (action === 'move') {
      assert.ok(current.dueAt>deadline.dueAt)
      assert.equal(plans().dueDeadlines(at+86400000).length,1)
    } else assert.equal(current.state,action==='kept' ? 'kept' : 'cancelled')
  }
})

test('核验期限才豁免闲聊限制，防重复、静音、总开关和宽限仍生效，过期与遗忘不结算', async t => {
  const {h,plans,say,points} = setup(t)
  const commitment = '我答应你明天15:30把照片交给你'
  await say(commitment,[open(commitment)])
  const at = Date.parse('2026-12-17T15:30:00+08:00')
  assert.equal(plans().dueForReminder(at-60000).length,1)
  assert.equal(plans().dueDeadlines(at-1).length,0)
  const [{deadline,promise}] = plans().dueDeadlines(at)
  assert.equal(plans().dueDeadlines(promise.graceUntil).length,0)
  const makeGate = (options={}) => new ProactiveGate({
    settings:gateSettings({dailyQuota:0, idleMinutes:25, ...options}),
    log:{warn(){},info(){},error(){}}, path:()=>undefined, now:()=>at,
    clock:()=>h.ctx.get('ondra-clock'),
    verifyDeadline:(...args)=>plans().verifyDeadline(...args),
  })
  const gate = makeGate()
  const request = {reason:'active',kind:'private',requireDurable:true,peerId:'desktop',
    conversationId:'main',personaId:h.core.ownerKey,itemId:'promise:'+promise.id,batchId:'due:'+at,
    text:'对了，那几张照片方便发给我了吗？', idleMinutes:0,deadline}
  const verdict = patch => gate.decide({...request,...patch}).verdict.code
  assert.equal(verdict({}),'ok')
  assert.equal(verdict({deadline:undefined}),'budget-exhausted')
  for (const patch of [{deadline:{...deadline,version:0}}, {personaId:'someone'}, {itemId:'todo:1'},
    {batchId:'due:1'},{kind:'group'},{peerId:'elsewhere'}]) assert.equal(verdict(patch),'invalid-deadline')
  assert.equal(makeGate({enable:false}).decide(request).verdict.code,'disabled')
  gate.mute(60000)
  assert.equal(verdict({}),'muted')
  gate.unmute()
  assert.equal(gate.deliver(request).action,'failed')
  assert.equal(gate.outbox().length,0)
  assert.equal(plans().promiseOf(promise.id).remindedAt,0)
  assert.equal(plans().dueDeadlines(at).length,1)
  h.core.forget(promise.factId,'忘掉',{confirm:'forget'})
  assert.equal(verdict({}),'invalid-deadline')
  assert.equal(points(),5)
})

test('并存两份约定，一句确认不颁两份奖励，迟到的成稿无法处理已改期原件', async t => {
  const {h,say,plans,points} = setup(t,{intakeOptions:{maxConcurrent:2}})
  await say(photo,[open(photo)])
  await say(important,[open(important,0,{important:'这对我很重要'})])
  const done = '约定的事我已经完成了'
  await say(done,[event('kept',done),event('kept',done,'P2')])
  assert.equal(plans().listOpen().length,2)
  const moved = '照片改到后天发'
  const origin = plans().listOpen().find(x => x.promise.text === photo).promise
  await say(sent,async () => {
    await say(moved,[{...event('move',moved),timeWord:'后天'}],'好',{room:'second'})
    return {facts:[],promises:[event('kept',sent)]}
  })
  const current = plans().promiseOf(origin.id)
  assert.equal(current.state,'open')
  assert.ok(current.dueAt>origin.dueAt)
  assert.equal(points(),5)
  await say(sent,[event('kept',sent)],'好',{id:'replayed'})
  assert.equal(points(),7)
  h.boot()
  await say(sent,[event('kept',sent)],'好',{id:'replayed'})
  assert.equal(points(),7)
  assert.equal(plans().listOpen()[0].promise.text,important)
})

test('被拒绝、只有一方、无有效证据的共同约定不成立，标签不能把否认变成欺骗', async t => {
  const {say,plans,points} = setup(t)
  const invite = '明天一起看电影吧'
  for (const [reply,quote] of [['不行','不行'],['这周有点忙','好啊'],['好啊','明天一起看电影吧']]) {
    await say(invite,[open(invite,0,{accepted:{messageIndex:1,quote}})],reply)
  }
  assert.equal(plans().listOpen().length,0)
  await say(important,[open(important,0,{important:'这对我很重要'})])
  for (const text of ['我没骗你','我不是故意骗你的','我忘了这件事','他说我故意骗了你','我怎么会骗你？']) {
    await say(text,[event('deceived',text)])
  }
  assert.equal(plans().listOpen().length,1)
  assert.equal(points(),5)
})

test('登记失败不留下孤立的记忆、误降级的待办或一次扣分', async t => {
  const {h,say,plans,points} = setup(t)
  h.db.exec("CREATE TRIGGER full BEFORE INSERT ON memory_promise BEGIN SELECT RAISE(ABORT,'busy'); END")
  await say(photo,[])
  assert.equal(plans().stats().promises.total,0)
  assert.equal(plans().stats().todos.total,0)
  assert.equal(h.db.prepare("SELECT count(*) AS n FROM memory_fact WHERE category='promise'").get().n,0)
  assert.equal(points(),5)
})

test('共同约定需要两方的原话，自己履约不改变对用户的信任，同批前后有序', async t => {
  const {h,say,plans,points} = setup(t,{batchSize:2})
  const invite = '明天一起看电影吧', yes = '好呀，明天见', done = '我们终于一起看完那部电影了'
  const opened = await say(invite,undefined,yes)
  await say(done,[open(invite,0,{accepted:{messageIndex:1,quote:yes}}),event('kept',done,0,2)])
  const p = h.db.prepare('SELECT * FROM memory_promise').get()
  assert.equal(p.party,'shared')
  assert.equal(p.state,'kept')
  assert.equal(p.source_raw_id,opened.rawId)
  assert.equal(h.core.getRaw(JSON.parse(p.history)[0].accepted).text,yes)
  assert.equal(points(),7)
  const self = '我答应你明天帮你选照片', result = '我已经把照片选好了'
  await say('可以帮我挑几张照片吗',undefined,self)
  await say('选好了没',[open(self,1),event('kept',result,1,3)],result)
  const own = h.db.prepare("SELECT * FROM memory_promise WHERE party='self'").get()
  assert.equal(own.state,'kept')
  assert.equal(h.core.getFact(own.fact_id).evidence[0].source,'SELF')
  assert.equal(h.core.getFact(own.fact_id).subject,'self')
  assert.equal(points(),7)
  assert.equal(h.requests.length,2)
})

test('失约按用户事先表达的重要性和本人说明的经过分档，不降低已达阶段', async t => {
  const {h,say,plans,points,rel} = setup(t)
  for (const [promise,action,statement,grade,delta] of [
    [photo,'missed','我忘了发照片，这回爽约了','minor',0],
    [important,'remedied','我忘了陪你复诊，已经主动帮你重新挂号了','minor',0],
    [important,'missed','说好陪你复诊，但我爽约了','moderate',-2],
    [photo,'deceived','照片我故意骗你的，根本没打算发','moderate',-2],
    [important,'deceived','说要陪你复诊，我承认我故意骗了你','severe',-5],
  ]) {
    await say(promise,[open(promise,0,promise === important ? {important:'这对我很重要'} : {})])
    const id = plans().listOpen()[0].promise.id
    h.db.exec('UPDATE relationship SET trust=0.40, stage=4')
    await say(statement,[event(action,statement)])
    const closed = plans().promiseOf(id)
    assert.equal(closed.state,'broken',statement)
    assert.equal(closed.history.at(-1).outcome,grade)
    assert.equal(points(),40+delta)
    assert.equal(rel().read().stage,4)
  }
})

test('改期保留原话与旧期限，明示取消和过期不扣分，也不误建待办', async t => {
  const {h,say,plans,points,at} = setup(t)
  await say(photo,[open(photo)])
  const p = plans().listOpen()[0].promise
  const move = '说好的照片改到后天发给你'
  const moved = await say(move,[{...event('move',move),timeWord:'后天'}])
  const current = plans().promiseOf(p.id)
  assert.equal(plans().listOpen().length,1)
  assert.equal(current.text,photo)
  assert.equal(current.history[0].dueAt,p.dueAt)
  assert.equal(current.history.at(-1).rawId,moved.rawId)
  assert.equal(current.dueAt-p.dueAt,86400000)
  assert.match(plans().statusForFact(p.factId,at()),/原时间失效，改期当时说的是「后天」/)
  const cancel = '我们取消发照片的约定吧'
  await say(cancel,[event('cancel',cancel)])
  assert.match(h.requests.at(-1).messages[0].content,/"movedTo":"后天"/)
  assert.equal(plans().promiseOf(p.id).state,'cancelled')
  await say('我没答应明天去看展',[])
  await say('如果有空我会明天陪你逛街',[])
  await say('明天提醒我交报名表',[])
  await say('我已经交了，不用提醒我了',[])
  assert.equal(plans().listTodos().length,0)
  assert.equal(plans().stats().todos.total,1)
  assert.equal(plans().listOpen().length,0)
  await say(photo,[open(photo)])
  plans().expire(at()+8*86400000)
  assert.equal(plans().stats().promises.expired,1)
  assert.equal(points(),5)
  assert.equal(h.db.prepare('SELECT count(*) AS n FROM relationship_promise').get().n,0)
})

test('聊天收尾让过期且未知结果的旧约让出名额，保留原件和其他角色的约定', async t => {
  const {h,say,plans,at} = setup(t)
  for (let i=1;i<=20;i++) await say('我答应你明天帮你挑第'+i+'组照片',[])
  const originals = plans().listOpen().map(item=>item.promise)
  assert.equal(originals.length,20)
  h.select('bob')
  await say(photo,[])
  h.select('alice')
  h.boot()
  const fresh = '我答应你明晚八点把合同发给你'
  await say(fresh,input => {
    assert.doesNotMatch(input.messages[0].content,/^P\d+ .*组照片/m)
    return {facts:[],promises:[]}
  },'好',{elapsed:8*86400000})
  assert.deepEqual(plans().listOpen(at()).map(item=>item.promise.text),[fresh])
  assert.equal(plans().stats().promises.expired,20)
  for (const original of originals) {
    assert.equal(h.core.getRaw(original.sourceRawId).text,original.text)
    assert.equal(plans().promiseOf(original.id).state,'expired')
    assert.match(plans().statusForFact(original.factId,at()),/结果未知/)
  }
  assert.equal(h.db.prepare('select count(*) as n from relationship_promise').get().n,0)
  h.select('bob')
  assert.equal(plans().stats().promises.open,1)
})

test('跨期限的一批按本人说话时间结算，重启后补提炼也不能把沉默当成失约', async t => {
  for (const timing of ['before','after','late-missed']) {
    const {h,say,plans,at} = setup(t,{batchSize:12})
    await say(photo)
    const p = plans().listOpen()[0].promise
    const expiry = p.graceUntil + 3*86400000
    const early = timing === 'before'
    const statement = timing === 'late-missed' ? '我忘了发照片，这回爽约了' : sent
    await say(early ? statement : '今天天气不错')
    h.boot()
    await say(early ? '聊点别的吧' : statement,[
      event(timing === 'late-missed' ? 'missed' : 'kept',statement,'P1',early ? 2 : 4),
    ],'好',{elapsed:expiry-at()})
    const actual = plans().promiseOf(p.id)
    assert.equal(actual.state,early ? 'kept' : 'expired',timing)
    const receipts = h.db.prepare('select outcome from relationship_promise').all()
    assert.deepEqual(receipts.map(row=>row.outcome),early ? ['kept'] : [],timing)
  }
})

test('只认实际展示的目标和完整原话，杜绝角色代答、截取否定、伪造来源、排练和中断', async t => {
  const {say,plans,points,h} = setup(t)
  await say(photo,[open(photo)])
  const p = plans().listOpen()[0].promise
  await say('能看到了吗',[event('kept',sent,'P1',1)],sent)
  await say('我没发照片给你',[event('kept','发照片给你')])
  await say('我还没发照片给你',[event('kept','我还没发照片给你')])
  await say('我没骗你',[event('deceived','我没骗你')])
  await say(sent,[{...event('kept',sent,'P6'),target:p,id:p.id,score:50}])
  await say(sent,[event('kept',sent)],'好',{rehearsal:true})
  await say(sent,[event('kept',sent)],'好',{aborted:true})
  await say('原来是这样',[event('kept',sent)])
  assert.equal(plans().promiseOf(p.id).state,'open')
  assert.equal(points(),5)
  h.select('bob')
  await say(sent,[event('kept',sent)])
  assert.ok(!h.requests.at(-1).messages[0].content.includes(photo))
  assert.equal(plans().promiseOf(p.id),undefined)
  assert.equal(points(),5)
  h.select('alice')
  await say(sent,() => {
    h.core.forget(p.factId,'忘掉',{confirm:'forget'})
    return {facts:[],promises:[event('kept',sent)]}
  })
  assert.equal(plans().promiseOf(p.id),undefined)
  assert.equal(points(),5)
})

test('明确延期却没有可计算的时间时，保留原约定并停止旧时间的提醒', async t => {
  const {say,plans,points} = setup(t)
  await say(photo,[open(photo)])
  const p = plans().listOpen()[0].promise
  const delay = '照片的事先延期，等我回来再发'
  await say(delay,[event('move',delay)])
  assert.equal(plans().promiseOf(p.id).state,'open')
  assert.equal(plans().dueForReminder(p.dueAt).length,0)
  assert.match(plans().statusForFact(p.factId),/新时间待核实/)
  const move = '照片改到后天发'
  await say(move,[{...event('move',move),timeWord:'后天'}])
  assert.ok(plans().promiseOf(p.id).dueAt>p.dueAt)
  assert.equal(points(),5)
})

test('承诺更新与关系回执同成同败，重启后重试，结果迟到仍归原角色', async t => {
  const {h,say,plans,rel} = setup(t)
  await say(photo,[open(photo)])
  const p = plans().listOpen()[0].promise
  h.db.exec("CREATE TRIGGER locked BEFORE INSERT ON relationship_promise BEGIN SELECT RAISE(ABORT,'busy'); END")
  const failed = await say(sent,[event('kept',sent)],'好',{allowFailure:true})
  assert.equal(failed.reason,'extract-failed')
  assert.equal(plans().promiseOf(p.id).state,'open')
  assert.equal(rel().read().trust,0.05)
  h.db.exec('DROP TRIGGER locked')
  h.boot()
  await say('我在',() => {
    h.select('bob')
    return {facts:[],promises:[event('kept',sent)]}
  })
  assert.equal(rel().read().trust,0.05)
  assert.equal(rel().read('owner:alice').trust,0.07)
  h.select('alice')
  assert.equal(plans().promiseOf(p.id).state,'kept')
})

test('提炼引用的确有其话，仍不能把他人的话、别的事、否认和改期当作本人失约', async t => {
  const {say,plans,points,h} = setup(t)
  for (const text of ['朋友说我答应明天替他取书','明天一起看电影吧','明天晴天','明天提醒我交报名表']) {
    await say(text,[open(text)])
  }
  assert.equal(plans().stats().promises.total,0)
  await say(important,[open(important,0,{important:'这对我很重要'})])
  h.db.exec('UPDATE relationship SET trust=0.4')
  const p = plans().listOpen()[0].promise
  for (const [action,text] of [
    ['missed','我忘了带钥匙'], ['missed','我没有在复诊这件事上爽约'],
    ['missed','我差点忘了陪你去复诊，还好赶上了'], ['missed','我险些在复诊这件事上爽约'],
    ['missed','我忘了明天几点复诊了'], ['missed','我没去医院复诊，改到下周吧'],
    ['missed','我忘了去复诊，但我已经重新挂号了'],
    ['missed','医院没有为我安排复诊'], ['missed','我复诊没问题啊'],
    ['deceived','朋友说我故意骗了你去复诊'], ['deceived','你说我故意骗了你去复诊'],
    ['kept','他今天来陪我复诊了'], ['kept','我明天会陪你去医院复诊'],
    ['cancel','我们不取消复诊吧'], ['move','复诊不要改到后天了'],
  ]) {
    await say(text,[{...event(action,text),timeWord:'后天'}])
    assert.deepEqual(plans().promiseOf(p.id),p,text)
  }
  await say('我忘了去复诊。后来已经补上了。',[event('missed','我忘了去复诊')])
  assert.deepEqual(plans().promiseOf(p.id),p)
  assert.equal(points(),40)
  assert.equal(h.db.prepare('SELECT count(*) AS n FROM relationship_promise').get().n,0)
})

test('同一批出现彼此矛盾的结论，保留原约定，到期后本人说明没有去仍可结算', async t => {
  const {say,plans,points,at} = setup(t,{batchSize:3})
  const missed = '我没去医院复诊', kept = '我刚才说错了，我去医院复诊了'
  await say(important)
  await say(missed)
  await say(kept,[
    open(important,0,{important:'这对我很重要'}), event('missed',missed,'P1',2), event('kept',kept,0,4),
  ])
  assert.equal(plans().stats().promises.open,1)
  assert.equal(points(),5)
  const [{promise}] = plans().listOpen()
  await say('那天的事我想说清楚',[],'好',{elapsed:promise.dueAt-at()+60000})
  const before = points()
  const final = '我确实没有去医院复诊'
  await say(final)
  await say('我想告诉你')
  await say('就是这样',[event('missed',final)])
  assert.equal(plans().stats().promises.broken,1)
  assert.equal(points(),before-2)
})

test('只引用了改口前的句子、或上一轮提问后另起话题，均不能结算', async t => {
  const {say,plans,points} = setup(t,{batchSize:2})
  await say(photo)
  await say('我在路上',[open(photo)])
  await say('白榆湾的照片发完了',undefined,'还没收到啊')
  await say('等等，刚才看错聊天框了，我没给你发，晚点传',[event('kept','白榆湾的照片发完了')])
  await say('我忘了发照片。我刚才说错了，是忘了回消息。')
  await say('我回来了',[event('missed','我忘了发照片')])
  await say('我在呢',undefined,'那几张照片发了吗？')
  await say('我已经去公园散步了',[event('kept','我已经去公园散步了','P1',2)])
  assert.equal(points(),5)
  assert.equal(plans().listOpen().length,1)
})

test('可以答应转达一句话，但引号里的承诺或自认欺骗不属于转述人', async t => {
  const {say,plans,points,h} = setup(t)
  const report = '书上写着「我答应明天陪你复诊。请记住这件事。」'
  await say(report,[open(report)])
  assert.equal(plans().stats().promises.total,0)
  const real = '我答应明天给你报平安，说「我到了。」'
  await say(real,[open(real)])
  const p = plans().listOpen()[0].promise
  assert.equal(p.text,real)
  assert.equal(p.timeWord,'明天')
  const quote = '我故意骗了你，根本没打算报平安'
  await say('我看到一句话「真的。'+quote+'。」',[event('deceived',quote)])
  assert.equal(plans().promiseOf(p.id).state,'open')
  assert.equal(points(),5)
  assert.equal(h.db.prepare('SELECT count(*) AS n FROM relationship_promise').get().n,0)
})

test('同类约定无法区分时不结算，完整的紧邻问句可以辨认短答「发了」', async t => {
  const {say,plans,h,points} = setup(t,{batchSize:2})
  const beach = '我答应你明天发海边的照片', hill = '我答应你明天发山上的照片'
  await say(beach)
  await say(hill,[open(beach),open(hill,2)])
  await say('照片发了')
  await say('嗯',[event('kept','照片发了')])
  assert.equal(plans().listOpen().length,2)
  await say('我回来啦',undefined,'海边的照片发了吗？')
  await say('发了',input => {
    const ref = input.messages[0].content.split('\n').find(row => row.startsWith('P') && row.includes(beach)).split(' ')[0]
    return {facts:[],promises:[event('kept','发了',ref,2)]}
  })
  assert.deepEqual(plans().listOpen().map(x => x.promise.text),[hill])
  assert.equal(points(),7)
  assert.equal(h.requests.length,3)
})

test('旧库升级补列后保留原状态和信任，缺原件不追算，一条损坏记录不影响其余约定', async t => {
  let prepared = false
  const {say,plans,h,points,rel} = setup(t,{beforePlans({store,core,relationship,at}) {
    if (prepared) return
    prepared = true
    // 1.0.6 原表没有角色、责任方、原句和经过列。
    const added = new Set(['owner_key','party','source_raw_id','settlement_source','history'])
    for (const spec of [TABLE_PROMISE_SPEC,TABLE_TODO_SPEC]) {
      store.ensureTable({...spec,columns:spec.columns.filter(c => !added.has(c.name)),
        indexes:spec.indexes.filter(i => !i.columns.some(c => added.has(c)))})
    }
    relationship.recordExchange(core.ownerKey,'legacy',false,at,10)
    store.runSql('UPDATE relationship SET trust=0.40, stage=3',[])
    for (const [state,text] of [['open',photo],['kept','我答应下周整理书单'],['broken','我答应明天带早餐']]) {
      const fact = core.addFact({kind:'fact', category:'promise', subject:'user', text, at, evidence:[{source:'USER',quote:text}]})
      store.insert('memory_promise',{id:state,fact_id:fact.id,text,state,created_at:at,due_at:at+86400000,
        remind_at:at,grace_until:at+172800000,settled_at:state==='open'?0:at,reminded_at:0,time_word:'明天'})
    }
  }})
  h.boot()
  assert.equal(points(),40)
  assert.equal(rel().read().stage,3)
  assert.equal(plans().promiseOf('kept').state,'kept')
  assert.equal(plans().promiseOf('broken').state,'broken')
  assert.equal(plans().promiseOf('open').text,photo)
  await say(sent,[event('kept',sent)])
  assert.equal(plans().promiseOf('open').state,'open')
  await say(important,[open(important)])
  h.db.exec("UPDATE memory_promise SET history='?' WHERE id='open'")
  assert.deepEqual(plans().listOpen().map(x => x.promise.text),[important])
  assert.equal(h.db.prepare('SELECT count(*) AS n FROM memory_promise').get().n,4)
  assert.equal(h.db.prepare('SELECT count(*) AS n FROM relationship_promise').get().n,0)
  assert.equal(points(),40)
})
