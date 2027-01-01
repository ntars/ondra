import assert from 'node:assert/strict'
import { test } from 'node:test'
import { DatabaseSync } from 'node:sqlite'
import { pipeline, candidate } from './support/memory_pipeline.mjs'
import { apply as graph } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/index.js'
import { apply as pool } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-pool/lib/index.js'
import { EventDirectory } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/events.js'
import { SqliteStore } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-store-sqlite/lib/port.js'
import { MemoryRepository } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/repository.js'
import { completeConfig as memorySettings } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/settings.js'
import { conversation, send } from './support/memory_conversation.mjs'

const day = 86400000
const setup = ({ctx}) => { graph(ctx,{}); pool(ctx,{}) }

function refsOf(request) {
  const lines = body(request).split('\n')
  const pick = keyword => lines.find(l=>/^R\d /.test(l) && l.includes(keyword))?.split(' ')[0]
  const bay = pick('白榆湾'), song = pick('松涛')
  assert.ok(bay && song, '缺少两场摄影大赛的前情\n' + body(request))
  return { bay, song }
}

async function multiMembership(t, { eventAnnotations = false, primary = '松涛', primaryStage = 'milestone', alsoStage = 'step', net } = {}) {
  const text = '白榆湾和松涛两场摄影大赛我都交了同一组老街夜景。'
  const h = pipeline(t, { batchSize: 1, setup: env => conversation(env, { eventAnnotations }), complete: (q, i) => {
    if (i === 1) return { facts: [episode('我报名了白榆湾摄影大赛。', '用户报名了白榆湾摄影大赛。', 'N1', 'open')] }
    if (i === 2) return { facts: [episode('我报名了松涛摄影大赛。', '用户报名了松涛摄影大赛。', 'N1', 'open')] }
    const { bay, song } = refsOf(q)
    const primaryRef = primary === '松涛' ? song : bay
    const otherRef = primary === '松涛' ? bay : song
    const netValue = typeof net === 'function' ? net({ bay, song }) : net
    return { facts: [episode(text, text, primaryRef, primaryStage, {
      event: { ref: primaryRef, stage: primaryStage, also: [{ ref: otherRef, stage: alsoStage }] },
      ...(netValue ? { net: netValue } : {}),
    })] }
  } })
  await h.say('我报名了白榆湾摄影大赛。')
  await h.say('我报名了松涛摄影大赛。')
  await h.say(text)
  h.boot()
  const shared = h.core.listFacts().find(row => row.text === text)
  assert.ok(shared, JSON.stringify(h.warnings))
  const start = keyword => h.core.listFacts().find(row => row.text.includes('报名') && row.text.includes(keyword))
  const eventOf = id => h.store.select('memory_event_member', { where: [{ column: 'fact_id', op: 'eq', value: id }] })[0]?.event_id
  return { h, shared, bayEvent: eventOf(start('白榆湾').id), songEvent: eventOf(start('松涛').id) }
}
const body = request => request.messages[0].content
function refFor(request,keyword) {
  const match = body(request).split('\n').find(l=>/^R[1-4] /.test(l) && l.includes(keyword))
  assert.ok(match,'缺少前情 '+keyword+'\n'+body(request))
  return match.split(' ')[0]
}
function episode(line,text,ref,stage,options={}) {
  return candidate(text,line,0,{purpose:'episode',...(ref ? {event:{ref,stage}} : {}),...options})
}
function eventsOf(h) {
  const rows = h.core.listFacts()
  const sources = new Map()
  h.core.recallableIds(rows,h.now(),{searchSources:sources})
  const index = h.ctx.get('ondra-memory-graph').events.index(rows.map(row=>({...row,searchSources:sources.get(row.id)})))
  return [...new Set(index.values())].filter(g=>g.id || g.items.length > 1)
}

test('进行中的事件在闲聊、其他经历和重启后仍可续接。后记不覆盖结局，重新开始才回到未定', async t=>{
  const turns = [
    ['报名了白榆湾摄影大赛。','用户报名白榆湾摄影大赛。','open'],
    ['相机送去修了。','用户的相机送修。'],
    ['外婆今天出院了。','用户的外婆出院。'],
    ['颁奖礼结束啦，我拿到了银奖。','用户拿到了银奖。','result'],
    ['白榆湾摄影大赛的纪念册寄来了。','用户收到纪念册。','step'],
    ['白榆湾摄影大赛通知重新评审，结果未定。','评委会重新评审，结果未定。','reopen'],
    ['最终改成金奖了。','用户最终获得金奖。','result'],
  ]
  const h = pipeline(t,{setup,batchSize:1,complete:(q,i)=>{
    const [line,text,stage] = turns[i-1]
    const ref = i===1 ? 'N1' : stage && refFor(q,'白榆湾')
    return {facts:[episode(line,text,ref,stage)]}
  }})
  let id
  for (const [i,[line]] of turns.entries()) {
    await h.say(line,undefined,'room',i===3 ? 15*day : day)
    h.boot()
    const groups = eventsOf(h)
    assert.equal(groups.length,1,JSON.stringify(h.warnings))
    const [group] = groups
    id ??= group.id
    assert.ok(id)
    assert.equal(group.id,id)
    assert.equal(group.result?.row.text,[3,4].includes(i)?turns[3][1]:i===6?turns[6][1]:undefined,body(h.requests[i]))
    assert.equal(group.items.length,[1,1,1,2,3,4,5][i])
    assert.equal(h.requests.length,i+1)
  }
  assert.equal(h.core.countFacts(),turns.length)
  assert.ok(h.core.listFacts().every(row=>row.revisions===0 && row.evidence.length===1))
  assert.doesNotMatch(JSON.stringify(h.store.select('memory_event_member')),/白榆湾|金奖|纪念册/)
  assert.doesNotMatch(JSON.stringify(h.requests),new RegExp(id))
})

test('同一批两场比赛各有起点和相同的入围通知，不把临时编号沿用到下一批', async t=>{
  const lines = ['我报名了白榆湾影展','我报名了松涛影展','第一场发来了入围通知','第二场也发来了入围通知']
  const h = pipeline(t,{setup,batchSize:4,complete:(_,n)=>({facts:n===1?lines.map((l,i)=>
    episode(l,i<2?l:'用户收到入围通知','N'+(i%2+1),i<2?'open':'milestone',
      {evidence:[{quote:l,messageIndex:i}]})):[episode('我参加了长跑','用户参加长跑','N1','open')]})})
  const ids = []
  for (const line of lines) ids.push((await h.say(line)).rawId)
  await h.say('我参加了长跑',undefined,'room',day)
  h.boot()
  const groups = eventsOf(h)
  assert.equal(groups.length,3,JSON.stringify(h.warnings))
  for (let i=0;i<2;i++) {
    const group = groups.find(g=>g.start.row.sourceRawId===ids[i])
    assert.deepEqual(group.items.map(s=>s.row.sourceRawId),[ids[i],ids[i+2]])
    assert.notEqual(group.id,'N1')
  }
})

test('离职时能归拢先前的单独片段，原内容、原话、版本和归池均不被改写',async t=>{
  const lines = ['我最近连续加班','今天领导批评了我','我开始投简历了','之前那些事都是我换工作的经过，今天正式离职了']
  const h = pipeline(t,{setup,batchSize:1,complete:(q,i)=>{
    const l=lines[i-1]
    const event=i===4?{ref:'N1',stage:'result',prior:['加班','批评','投简历'].map(s=>refFor(q,s))}:undefined
    return {facts:[episode(l,l,undefined,undefined,{event})]}
  }})
  for(const l of lines.slice(0,3)) await h.say(l)
  const before = h.core.listFacts().map(r=>[r,h.ctx.get('ondra-memory-pool').assignOf(r.id)])
  await h.say(lines[3])
  assert.deepEqual(eventsOf(h)[0]?.items.map(item=>item.row.text),lines,JSON.stringify(h.warnings))
  for (const [row,assignment] of before) {
    assert.deepEqual(h.core.getFact(row.id),row)
    assert.deepEqual(h.ctx.get('ondra-memory-pool').assignOf(row.id),assignment)
  }
})

test('未入库的上批起点只能凭同会话原文和本批已落库的进展补回，不能只靠旧话造事件',async t=>{
  const first='报名了苔原摄影比赛。'
  const last='苔原摄影比赛今天公布了结果，我拿了金奖'
  for(const mode of ['正常','漏引文','无进展','跨会话','错误引用','失效']) {
    const h=pipeline(t,{setup,batchSize:1,complete:(q,i)=>{
      if(i!==7) return {facts:[]}
      const hint = body(q).match(/未收录前情 \[(\d+)\] USER: 报名了苔原摄影比赛/)
      if(mode==='跨会话') assert.equal(hint,null)
      const quote=mode==='错误引用'?'报名了':first
      if(mode==='失效') h.store.update('memory_raw',{id:original.rawId},{redacted:1})
      return {facts:[
        candidate(first,quote,Number(hint?.[1]??22),{purpose:'episode',event:{ref:'N1',stage:'open'}}),
        ...(mode==='无进展'?[]:[episode(mode==='漏引文'?'不存在的引文':last,'用户获得金奖','N1','result')]),
      ]}
    }})
    const original=await h.say(first)
    for(let i=0;i<5;i++) await h.say('好呀')
    const result=await h.say(last,undefined,mode==='跨会话'?'other':'room')
    const back=h.core.listFacts().find(r=>r.sourceRawId===original.rawId)
    assert.equal(!!back,mode==='正常',mode+' '+JSON.stringify(h.warnings))
    if (back) {
      const group=eventsOf(h)[0]
      assert.deepEqual(group.items.map(i=>i.row.sourceRawId),[original.rawId,result.rawId])
      assert.equal(back.createdAt,h.core.getRaw(original.rawId).createdAt)
      assert.equal(group.result.row.evidence.length,1)
    }
  }
})

test('模型不能越过已发送的编号、主体、会话和版本，亦不能把两件已成形的事自动合并',async t=>{
  for (const stop of ['伪造','改口','封存','海马体','换角色','换会话','主体','冲突','合并','撤回']) {
    const first='我准备参加白榆湾摄影比赛'
    const next='今天收到一份通知'
    const h=pipeline(t,{setup,batchSize:1,complete:(q,i)=>{
      if(i===1) return {facts:[episode(first,first,stop==='冲突'?undefined:'N1','open')]}
      if(i===2) return {facts:[episode('相机已经送去维修','用户的相机正在维修','N1','open')]}
      const ref=stop==='伪造'?'R4':stop==='换角色'||stop==='换会话'?'R1':refFor(q,'白榆湾')
      if(stop==='改口') h.core.revise(original.id,'没有参加比赛')
      if(stop==='撤回') h.core.forget(original.id,'撤回',{confirm:'forget'})
      if(stop==='封存') h.core.seal(original.id)
      if(stop==='海马体') h.ctx.get('ondra-memory-pool').reassign(original.id,'hippocampus','待复核')
      const mark={ref,stage:'result',...(stop==='合并'?{prior:[refFor(q,'相机')]}:{})}
      return {facts:[episode(next,'收到一份通知',null,null,{subject:stop==='主体'?'小禾':'user',event:mark}),
        ...(stop==='冲突'?[episode('另有一封邮件','另收到邮件',null,null,{event:{ref:'N1',stage:'step',prior:[ref]}})]:[])]}
    }})
    await h.say(first)
    const original=h.core.listFacts()[0]
    await h.say('相机已经送去维修')
    if(stop==='换角色') h.select('bob')
    const sent=await h.say(next+'，另有一封邮件',undefined,stop==='换会话'?'other':'room')
    if(['换角色','换会话'].includes(stop)) assert.doesNotMatch(body(h.requests[2]),/白榆湾/)
    assert.equal(eventsOf(h).some(g=>g.items.length>1),false,stop)
    assert.ok(h.core.listFacts().some(r=>r.sourceRawId===sent.rawId),stop+' '+JSON.stringify(h.warnings))
  }
})

test('同句的心情到期或被接替，面试仍能续接录用和入职，不再借用整句与检索别名',async t=>{
  const first='上午去青禾设计院面试，脑子现在还是木的。'
  const offer='我收到录用通知了！'
  const start='今天正式入职了！'
  const ask='青禾设计院那次面试最后怎么样了？'
  for(const mode of ['到期前已录用','归档后才录用','心情已平复']) {
    const h=pipeline(t,{setup:conversation,batchSize:1,complete:q=>{
      const line=body(q).split('\n')[0]
      if(line.includes(first)) return {facts:[
        episode('上午去青禾设计院面试','用户去青禾设计院面试。','N1','open',{cues:['求职面谈']}),
        candidate('用户脑子还是木的。','脑子现在还是木的',0,{category:'feeling',purpose:'mood'}),
      ]}
      if(line.includes('平复')) return {facts:[candidate('用户已经平复。','我已经平复了',0,{category:'feeling',purpose:'mood'})]}
      const text=line.includes(offer)?offer:start
      return {facts:[episode(text,text,refFor(q,'青禾设计院'),text===offer?'milestone':'result')]}
    }})
    const origin=await h.say(first)
    const mood=h.core.listFacts().find(row=>row.channel==='affect')
    const initial=h.core.getRaw(origin.rawId)
    const raw=[{rawId:initial.id,text:initial.text,role:initial.role}]
    assert.equal(h.core.historicalLines(raw).length,1)
    assert.match(send(h,'求职面谈'),/青禾/)
    if(mode==='到期前已录用'){
      await h.say(offer,undefined,'room',day)
      const at=initial.createdAt+3*day
      assert.match(send(h,ask,{at:at-1,conversationId:'before'}),/录用通知/)
      const after=send(h,ask,{at,conversationId:'after'})
      assert.match(after,/录用通知/)
      assert.doesNotMatch(after,/木的/)
    } else if(mode==='归档后才录用') {
      assert.ok(h.core.archiveDue(h.now()+3*day).includes(mood.id))
      h.boot()
      await h.say(offer,undefined,'room',4*day)
    } else {
      await h.say('我已经平复了')
      await h.say(offer)
    }
    await h.say(start,undefined,'room',mode==='到期前已录用'?3*day:5000)
    assert.doesNotMatch(body(h.requests.at(-1)),/木的|求职面谈/)
    h.boot()
    assert.deepEqual(h.core.historicalLines(raw),[])
    assert.equal(send(h,'求职面谈'),'')
    const history=send(h,'从头讲讲青禾设计院面试的经过')
    assert.match(history,/青禾设计院[\s\S]*录用通知[\s\S]*正式入职/,mode+' '+JSON.stringify(h.warnings))
    assert.doesNotMatch(history,/木的|求职面谈/)
    assert.equal(h.core.getRaw(initial.id).text,first)
    // 主动封存即刻生效，不能把它当作正常的情绪轮替。
    h.core.seal(mood.id)
    assert.doesNotMatch(send(h,ask,{conversationId:'sealed'}),/录用通知|正式入职|木的/)
  }
})

const contest=[
  ['我报名了白榆湾摄影大赛。','用户报名了白榆湾摄影大赛。','open'],
  ['选了那组老街的夜景交上去。','用户提交了老街夜景组照。','step'],
  ['初审入围了！','用户初审入围。','milestone'],
  ['评委说要补一份肖像授权书。','评委要求用户补交肖像授权书。','step'],
  ['摊主终于签字同意了，材料补齐了。','摊主签字后用户补齐了材料。','step'],
  ['颁奖礼结束啦，我拿到了银奖。','用户在颁奖礼上拿到了银奖。','result'],
]
const contestQuestion='那场白榆湾摄影大赛最后怎么样了？'
const narrative='从头讲讲白榆湾摄影大赛的经过'
function contestsIn(prompt,steps=contest) {
  return steps.flatMap(([,text],i)=>prompt.includes(text)?[i+1]:[])
}
async function story(t,mode='batch',steps=contest) {
  const h=pipeline(t,{setup:conversation,batchSize:12,complete(q,n) {
    const lines=body(q).split('\n')
    const facts=[]
    for(const [i,[original,text,stage]] of steps.entries()) {
      const row=lines.find(line=>line.startsWith('[') && line.includes('USER: '+original))
      if(!row) continue
      const index=Number(row.match(/^\[(\d+)\]/)[1])
      const ref=n===1?'N1':refFor(q,steps[i-1][1])
      const hint=mode==='old' ? i===0 ? {} : {related:{ref,mode:'continue'}} : {event:{ref,stage}}
      facts.push(candidate(text,original,index,{purpose:'episode',...hint}))
    }
    return {facts}
  }})
  if(mode==='one') for(let j=steps.length;j<12;j++) await h.say('嗯，知道了','好呀')
  for(const [line] of steps) {
    if(mode==='batch') for(let j=0;j<11;j++) await h.say('嗯，知道了','好呀','room',40000)
    await h.say(line,'嗯，我听着呢。','room',['batch','one'].includes(mode)?40000:day)
  }
  assert.equal(h.requests.length,mode==='one'?1:steps.length)
  assert.equal(h.core.countFacts(),steps.length,JSON.stringify(h.warnings))
  h.boot()
  return h
}

test('摄影赛六个节点无论拆成六批、六天、同批还是旧版续接，重启后都能从任一端找到全过程',async t=>{
  for(const mode of ['batch','days','one','old']) {
    const h=await story(t,mode)
    if(mode==='old') assert.equal(h.store.count('memory_event_member'),0)
    const result=send(h,contestQuestion)
    assert.deepEqual(contestsIn(result),[1,6],mode+' '+result)
    assert.doesNotMatch(result,/授权书|入围|补齐/)
    const full=send(h,'从头讲讲')
    assert.deepEqual(contestsIn(full),[1,2,3,4,5,6],mode+' '+full)
    const positions=contest.map(([,text])=>full.indexOf(text))
    assert.deepEqual(positions,[...positions].sort((a,b)=>a-b))
    assert.deepEqual(contestsIn(send(h,'那最后怎么样了？')),[1,6])
    assert.equal(send(h,'然后呢？'),'')
    const reverse=send(h,'我拿银奖那次是怎么回事？',{conversationId:'reverse'})
    assert.deepEqual(contestsIn(reverse),[1,2,3,4,5,6],reverse)
    const oneStep=send(h,'当时为什么要补肖像授权书？',{conversationId:'detail'})
    assert.match(oneStep,/授权书/)
    assert.doesNotMatch(oneStep,/银奖|白榆湾/)
    assert.equal(h.requests.length,mode==='one'?1:6)
    if(mode==='old') assert.equal(h.store.count('memory_event_member'),0)
  }
})

test('后记不顶替结果，长事件限量回顾，预算紧张时仍优先带出起点与结局',async t=>{
  const steps=[...contest,
    ...['可乐','麻薯','奶茶','咖啡','布丁','薄荷'].map(s=>['我在庆功宴上点了'+s,'用户在庆功宴上点了'+s,'step']),
    ['今天我收到纪念相册了','用户收到纪念相册','step']]
  const h=await story(t,'batch',steps)
  const result=send(h,contestQuestion)
  assert.match(result,/银奖/)
  assert.doesNotMatch(result,/相册|庆功宴/)
  const all=send(h,narrative,{conversationId:'all'})
  assert.equal(contestsIn(all,steps).length,6,all)
  for(const key of ['白榆湾','入围','银奖','相册']) assert.ok(all.includes(key),all)
  const tiny=h.ctx.get('ondra-prompt-inject').plan({query:narrative,at:h.now(),budgetChars:155})
  assert.ok(tiny.usedChars<=155)
  const packed=tiny.segments.find(s=>s.id==='recall').text
  assert.match(packed,/白榆湾/)
  assert.match(packed,/银奖/)
  assert.equal(send(h,narrative,{conversationId:'zero',budgetChars:1}),'')
  assert.equal(send(h,'那最后怎么样了？',{conversationId:'zero'}),'')
})

test('同一轮问联赛和借鞋，两件事的结果都能直接命中，不把下一句代词硬接给其中一件',async t=>{
  const lines=[
    ['我参加了飞盘联赛','N1','open'],
    ['飞盘联赛时我把球鞋借给小满','N2','open'],
    ['飞盘联赛中我们队进了四强','N1','result'],
    ['小满把球鞋还给我了','N2','result']]
  const a='飞盘联赛最后怎么样了？', b='小满把球鞋还给我了吗？'
  for (const eventAnnotations of [false,true]) {
    const h=pipeline(t,{batchSize:4,setup:env=>conversation(env,{eventAnnotations}),
      complete:()=>({facts:lines.map(([text,ref,stage],i)=>
        candidate(text,text,i,{purpose:'episode',event:{ref,stage}}))})})
    for (const [text] of lines) await h.say(text)
    assert.equal(eventsOf(h).length,2)
    for (const query of [a+b,a+'\n'+b,b+'\n'+a,'联赛和球鞋后来怎么样了？',
      '飞盘联赛结果呢？小满的球鞋呢？','飞盘联赛怎么样了？\n球鞋呢？']) {
      h.boot()
      const reply=send(h,query)
      assert.match(reply,/进了四强/)
      assert.match(reply,/球鞋还给我了/)
      assert.equal(send(h,'后来呢？'),'')
    }
    h.boot()
    const single=send(h,'飞盘联赛时我借给小满的球鞋后来怎么样了？')
    assert.match(single,/球鞋还给我了/)
    assert.doesNotMatch(single,/进了四强/)
    assert.equal(h.requests.length,1)
  }
})

test('有事件分组时仍能沿原有同主题边联想，封存后不能借这条边重现',async t=>{
  const lines=['我参加了云台古镇写生活动','我在山顶画完了水彩画','我把画送给外公了']
  const h=pipeline(t,{batchSize:3,setup:conversation,complete:()=>({facts:lines.map((text,i)=>
    candidate(text,text,i,{purpose:'episode',...(i<2?{event:{ref:'N1',stage:i?'result':'open'}}:{})}))})})
  for (const line of lines) await h.say(line)
  const [group]=eventsOf(h)
  const gift=h.core.listFacts().find(f=>f.text===lines[2])
  const graph=h.ctx.get('ondra-memory-graph')
  graph.link({from:group.start.row.id,to:gift.id,relation:'same_topic',weight:0.9,at:h.now()})
  const query='云台古镇写生活动最后怎么样了？'
  const reply=send(h,query)
  assert.match(reply,/水彩画/)
  assert.match(reply,/送给外公/)
  assert.equal(reply.split('送给外公').length,2)
  h.core.seal(gift.id)
  h.boot()
  assert.doesNotMatch(send(h,query),/送给外公/)
})

test('两场摄影大赛同时存在，给出名字可找结局，只有通称时不猜，也不让追问串场',async t=>{
  const lines=[
    ['我报名白榆湾摄影大赛','用户报名白榆湾摄影大赛','N1','open'],
    ['我报名松涛摄影大赛','用户报名松涛摄影大赛','N2','open'],
    ['第一场我拿了银奖','用户获得银奖','N1','result'],
    ['第二场我没入围','用户未入围','N2','result']]
  const h=pipeline(t,{batchSize:4,setup:conversation,complete:()=>({facts:lines.map(([quote,text,ref,stage],i)=>
    candidate(text,quote,i,{purpose:'episode',event:{ref,stage}}))})})
  for(const [line] of lines) await h.say(line)
  const ambiguous=send(h,'还记得我参加的摄影大赛吗？')
  assert.match(ambiguous,/松涛/)
  assert.match(ambiguous,/白榆湾/)
  assert.doesNotMatch(ambiguous,/银奖|未入围/)
  assert.equal(send(h,'那最后怎么样了？'),'')
  const named=send(h,contestQuestion,{conversationId:'clear'})
  assert.match(named,/白榆湾/)
  assert.match(named,/银奖/)
  assert.doesNotMatch(named,/松涛|未入围/)
  const next=send(h,'上次松涛摄影大赛最后怎么样了？',{conversationId:'clear'})
  assert.match(next,/未入围/)
  assert.doesNotMatch(next,/银奖|白榆湾/)
  assert.doesNotMatch(send(h,'那最后怎么样了？',{conversationId:'clear'}),/银奖|白榆湾/)
})

async function twoResults(t) {
  const line='南浦摄影大赛和石桥摄影大赛都出成绩了。'
  const works='南浦交的是一组渡船，石桥交的是旧街的猫。'
  const left='南浦给了我铜奖。',right='猫那组落选了。'
  const notice='原来的成绩作废，全部重新评审。新结果还没说，等评委会复核以后再通知。'
  const candidateFor=(text,quote,n,ref)=>candidate(text,quote,n,{purpose:'episode',
    event:{ref,stage:'result'},evidence:[line,works,quote].map((s,i)=>({messageIndex:i===2?n:i,quote:s}))})
  const h=pipeline(t,{batchSize:4,setup:conversation,complete:(q,i)=>{
    if(i===1) return {facts:[
      candidateFor('用户报名石桥摄影大赛，提交旧街的猫组照，猫那组落选。',right,3,'N2'),
      candidateFor('用户报名南浦摄影大赛，提交渡船组照，获铜奖。',left,2,'N1'),
    ]}
    if(i===2) return {facts:[episode(notice,notice,refFor(q,'南浦'),'reopen')]}
    return {facts:[]}
  }})
  for(const text of [line,works,left,right]) await h.say(text)
  h.boot()
  return {h,review:async()=>{
    await h.say('南浦摄影大赛又发通知了。'+notice,undefined,'room',day)
    h.boot()
    assert.equal(eventsOf(h).find(group=>group.start.row.text.includes('南浦')).state.stage,'reopen')
  }}
}

test('同句提到两场比赛，可按各自的名称或作品追问，泛问和同时点名不选边',async t=>{
  const {h,review}=await twoResults(t)
  for (const revised of [false,true]) {
    if (revised) await review()
    for (const query of ['南浦摄影大赛最后怎么样了？','渡船那组最后怎么样了？','铜奖后来怎么样了？']) {
      const answer=send(h,query,{conversationId:query})
      assert.match(answer,/南浦.*铜奖/,query+' '+answer)
      assert.doesNotMatch(answer,/石桥|旧街|落选/)
      if (revised) {
        assert.match(answer,/此前的结果，以后续为准[\s\S]*作废.*重新评审/)
        assert.match(send(h,'从头讲讲',{conversationId:query}),/铜奖[\s\S]*重新评审/)
      }
    }
    for (const query of ['石桥摄影大赛最后怎么样了？','旧街的猫那组后来呢？']) {
      const other=send(h,query,{conversationId:query})
      assert.match(other,/石桥.*落选/)
      assert.doesNotMatch(other,/南浦|铜奖|重评|作废/)
    }
    for (const query of ['还记得我那场摄影大赛吗？','南浦和石桥摄影大赛的结果呢？']) {
      const many=send(h,query,{conversationId:query})
      assert.match(many,/指代未定/)
      if (revised) assert.doesNotMatch(many,/铜奖/)
      assert.equal(send(h,'那最后怎么样了？',{conversationId:query}),'')
    }
  }
})

test('问到旧结果时不能通过预算、清晰度、封存或周年回顾单独带回失效结论',async t=>{
  const {h,review}=await twoResults(t)
  await review()
  const q='南浦摄影大赛最后怎么样了？'
  const latest=h.core.listFacts().find(row=>row.text.includes('重新评审'))
  const old=h.core.listFacts().find(row=>row.text.includes('铜奖'))
  const inject=h.ctx.get('ondra-prompt-inject')
  const plan=opts=>inject.render({query:q,at:h.now(),...opts}).text
  assert.match(plan({}),/此前的结果，以后续为准[\s\S]*作废/)
  for(const budgetChars of [70,90,110,130,150,180,210]){
    const text=plan({budgetChars})
    if(text.includes('铜奖')) assert.match(text,/重新评审/)
  }
  assert.doesNotMatch(plan({only:['anniversary'],at:old.createdAt+30*day}),/铜奖/)
  const later=h.now()+10*day
  h.core.scoreForFact=row=>({score:row.id===latest.id?0.1:1})
  assert.doesNotMatch(plan({at:later}),/铜奖|作废/)
  h.core.seal(latest.id)
  h.boot()
  assert.doesNotMatch(send(h,q),/作废|铜奖|石桥/)
  const fallback=h.ctx.get('ondra-memory-recall').search({text:'铜奖',at:h.now(),graphSeeds:0})
  assert.deepEqual(fallback.hits,[])
  assert.equal(h.core.getFact(old.id).text,old.text)
})

test('旧片段没有单独的结局标记时，重审后的普通后记也不能盖掉当前状态',async t=>{
  const steps=[
    ['南浦摄影大赛出成绩了，拿了铜奖','南浦摄影大赛获得铜奖','step'],
    ['原成绩作废，全部重新评审','原成绩作废，全部重新评审','reopen'],
    ['旧奖状还会留着','用户会保留旧奖状','step'],
  ]
  const h=await story(t,'days',steps)
  assert.equal(eventsOf(h)[0].state.stage,'reopen')
  const answer=send(h,'南浦摄影大赛最后怎么样了？')
  assert.match(answer,/南浦[\s\S]*重新评审/)
  assert.doesNotMatch(answer,/保留旧奖状/)
  const progress=send(h,'南浦摄影大赛有什么进展？',{conversationId:'progress'})
  assert.match(progress,/重新评审[\s\S]*旧奖状/)
  assert.match(send(h,'那最后怎么样了？',{conversationId:'progress'}),/重新评审/)
})

test('同一批先出结果再重审，按已入库引文的先后判断；不能重开未来、别组或未核实的结果',async t=>{
  const first='我的木版画获奖了。',review='评委会通知原成绩作废，全部重新评审。'
  for (const mode of ['正常','倒序','别组','无出处']) {
    const h=pipeline(t,{batchSize:1,setup:conversation,complete:()=>({facts:[
      episode(review,review,'N1','reopen'),
      episode(mode==='无出处'?'没有这句':first,first,mode==='别组'?'N2':'N1','result'),
    ]})})
    await h.say(mode==='倒序'?review+first:first+review)
    h.boot()
    const marks=h.store.select('memory_event_member')
    if(mode==='正常') {
      assert.deepEqual(eventsOf(h)[0].items.map(item=>item.stage),['past','reopen'])
      assert.match(send(h,'木版画最后怎么样了？'),/此前的结果[\s\S]*重新评审/)
    } else {
      assert.ok(marks.every(item=>item.stage==='result'),mode)
      assert.equal(marks.length,mode==='无出处'?0:1)
      assert.ok(h.core.listFacts().some(f=>f.text===review))
    }
  }
})

test('录用和入职都是明确结果，入职成为当前进度时不把先前的录用说成作废',async t=>{
  const steps=[
    ['我去青禾设计院面试了','用户去青禾设计院面试','open'],
    ['收到了录用通知','用户收到了录用通知','result'],
    ['今天正式入职了','用户今天正式入职了','result'],
  ]
  const h=await story(t,'one',steps)
  const history=send(h,'从头讲讲那次面试的经过')
  assert.match(history,/此前的结果.*录用通知[\s\S]*正式入职/)
  assert.doesNotMatch(history,/作废|失效/)
})

test('事件索引不能绕过失效原话、修改、权限、分池或拆分，旧链的失效节点也不作跳板',async t=>{
  for(const action of ['封存','改口','撤回','换角色','拆分','换池','原话被改','旧链']) {
    const h=await story(t,action==='旧链'?'old':'one')
    const find=key=>h.core.listFacts().find(row=>row.text.includes(key))
    const result=find('银奖')
    assert.match(send(h,'还记得白榆湾摄影大赛吗？'),/银奖/)
    if(action==='封存') h.core.seal(result.id)
    if(action==='改口') h.core.revise(result.id,'那是朋友的成绩。')
    if(action==='撤回') h.core.forget(result.id,'撤回',{confirm:'forget',withdrawal:true})
    if(action==='换角色') h.select('bob')
    if(action==='拆分') assert.equal(h.ctx.get('ondra-memory-graph').events.detach(result.id),true)
    if(action==='换池') h.ctx.get('ondra-memory-pool').reassign(result.id,'hippocampus','待核对')
    if(action==='原话被改') h.store.update('memory_raw',{id:result.sourceRawId},{text:'我没有参加比赛'})
    if(action==='旧链') h.core.seal(find('入围').id)
    assert.doesNotMatch(send(h,'那最后怎么样了？'),/银奖|朋友的成绩/,action)
    h.boot()
    const prompt=send(h,narrative)
    assert.doesNotMatch(prompt,/银奖|朋友的成绩/,action)
    if(action==='换角色') assert.equal(prompt,'')
    if(action==='旧链') assert.doesNotMatch(prompt,/授权书|入围/)
    if(action==='拆分') assert.match(send(h,'银奖'),/银奖/)
  }
})

test('每个事件节点独立淡忘，结果的细节与被撤回的结果不能通过事件索引带回',async t=>{
  const turns=['我报名了白榆湾摄影大赛','我拿银奖了。颁奖时坐在第三排。领奖地点是牡丹巷。']
  const h=pipeline(t,{batchSize:1,setup:conversation,complete:(q,i)=>({facts:i>2?[]:[
    episode(turns[i-1],i===1?'用户报名了白榆湾摄影大赛。':'用户拿到银奖。',i===1?'N1':refFor(q,'白榆湾'),
      i===1?'open':'result',i===1?{topic:'白榆湾'}:{scene:'颁奖时坐在第三排。',detail:'领奖地点是牡丹巷。'})
  ]})})
  for(const line of turns) await h.say(line)
  assert.match(send(h,contestQuestion),/牡丹巷/)
  const start=h.core.listFacts().find(r=>r.text.includes('白榆湾'))
  h.core.scoreForFact=row=>({score:row.id===start.id?1:0.25})
  const later=send(h,contestQuestion,{at:h.now()+10*day,conversationId:'later'})
  assert.match(later,/银奖/)
  assert.doesNotMatch(later,/牡丹巷|第三排/)
  await h.say('后来白榆湾摄影大赛的颁奖礼还挺有意思的',undefined,'room',10*day)
  assert.match(body(h.requests.at(-1)),/银奖/)
  assert.doesNotMatch(body(h.requests.at(-1)),/牡丹巷|第三排/)
  await h.say('上次的白榆湾摄影大赛，颁奖的是谁来着？',undefined,'other')
  assert.doesNotMatch(body(h.requests.at(-1)),/^R\d |银奖|牡丹巷/m)
  h.core.scoreForFact=()=>({score:0.1})
  const faded=send(h,contestQuestion,{at:h.now()+12*day,conversationId:'faded'})
  assert.doesNotMatch(faded,/银奖|牡丹巷|第三排|同一件事·结果/)
  await h.say('后来白榆湾摄影大赛办得如何',undefined,'room',day)
  assert.doesNotMatch(body(h.requests.at(-1)),/银奖|牡丹巷|第三排|ended/)
  assert.match(h.core.listFacts().find(row=>row.id!==start.id).text,/牡丹巷/)
})

test('只拿事情本身辨认事件，不能把“经过、结果、进展、最后”当成区分不同事件的证据',async t=>{
  const other=['最后我还是把电动车送修了','体检结果出来了，一切正常','我经过海棠路时买了两斤苹果','我给领导写了项目进展报告']
  const steps=[contest[0],contest[2],contest[5],...other.map(text=>[text,text])]
  const h=pipeline(t,{batchSize:steps.length,setup:conversation,complete:()=>({facts:steps.map(([quote,text,stage],i)=>
    candidate(text,quote,i,{purpose:'episode',...(stage?{event:{ref:'N1',stage}}:{})}))})})
  for (const [line] of steps) await h.say(line)
  for(const question of [contestQuestion,'上次摄影大赛结果如何？',narrative,'白榆湾摄影大赛进展如何了']) {
    const prompt=send(h,question,{conversationId:question})
    assert.match(prompt,/银奖/)
    assert.doesNotMatch(prompt,/电动车|体检|海棠路|报告/)
    assert.match(send(h,'后来结果怎么样了？',{conversationId:question}),/银奖/)
  }
  assert.match(send(h,'我的体检结果呢？'),/体检/)
  assert.doesNotMatch(send(h,'后来结果怎么样了？',{conversationId:'fresh'}),/体检|银奖/)
})

test('旧片段同时连到两场比赛时不靠写入顺序选边，拆出后重启不再自动接回',async t=>{
  const lines=['我报名了白榆湾摄影大赛','我报名了松涛摄影大赛','我收到入围通知','我收到了参展证明']
  for(const reversed of [true,false]) {
    const h=pipeline(t,{batchSize:4,setup:conversation,complete:()=>({facts:lines.map((l,i)=>
      candidate(l,l,i,{purpose:'episode',...(i<2?{event:{ref:'N'+(i+1),stage:'open'}}:{})}))})})
    for(const text of lines) await h.say(text)
    const graph=h.ctx.get('ondra-memory-graph')
    const ids=lines.map(l=>h.core.listFacts().find(r=>r.text===l).id)
    const links=[[0,2],[2,3],[3,1]]
    for(const [a,b] of reversed?links.reverse():links)
      assert.ok(graph.link({from:ids[a],to:ids[b],relation:'continuation',at:h.now()}).created)
    for (const name of ['白榆湾','松涛']) {
      const answer=send(h,'从头讲讲'+name+'的经过',{conversationId:name})
      assert.ok(answer.includes(name))
      assert.doesNotMatch(answer,/入围|参展/)
    }
    const unclear=send(h,'你还记得入围通知吗？')
    assert.match(unclear,/入围/)
    assert.doesNotMatch(unclear,/白榆湾|松涛/)
    assert.equal(send(h,'后来呢？'),'')
    assert.equal(graph.unlink(ids[1],ids[3],'continuation'),1)
    assert.match(send(h,narrative),/参展/)
    assert.equal(graph.events.detach(ids[2]),true)
    h.boot()
    assert.doesNotMatch(send(h,narrative),/入围|参展/)
    assert.match(send(h,'入围通知'),/入围/)
    assert.equal(h.core.countFacts(),4)
  }
})

test('同一批两件事，第一组索引写到一半失败只回滚这一组，原事实和第二组仍完整',async t=>{
  const lines=['我报名了白榆湾摄影大赛','我拿到了银奖','我去青禾面试','我收到录用通知了']
  const h=pipeline(t,{batchSize:4,setup:conversation,complete:()=>({facts:lines.map((l,i)=>
    candidate(l,l,i,{purpose:'episode',event:{ref:i<2?'N1':'N2',stage:i%2?'result':'open'}}))})})
  const upsert=h.store.upsert.bind(h.store)
  let writes=0
  h.store.upsert=(table,row)=>{
    if (table==='memory_event_member' && ++writes===2) throw new Error('模拟索引故障')
    return upsert(table,row)
  }
  for(const text of lines) await h.say(text)
  h.boot()
  assert.equal(h.core.countFacts(),4)
  assert.equal(h.requests.length,1)
  assert.equal(h.store.count('memory_event_member'),2)
  assert.doesNotMatch(send(h,contestQuestion),/银奖/)
  assert.match(send(h,'青禾面试的结果呢？'),/录用通知/)
})

test('跨批借来的通称只在前情原版本仍属于同一事件时有效，不写入独立正文',async t=>{
  const lines=['我把白榆湾那组照片投给海风影展了。','评委发名单了，我拿到了银奖。']
  const question='还记得我上次参加的摄影比赛吗？'
  for(const action of ['封存','拆分','改口','撤回','本批独立表述']) {
    const text=action==='本批独立表述'?'用户获得了银奖。':'用户在海风影展拿到银奖。'
    const h=pipeline(t,{batchSize:1,setup:conversation,complete:(q,i)=>({facts:i===1
      ? [episode(lines[0],'用户在海风影展投稿。','N1','open',{cues:['照片参展']})]
      : [episode(lines[1],text,refFor(q,'海风影展'),'result',{cues:['摄影比赛获奖']})]})})
    for(const line of lines) await h.say(line)
    h.boot()
    const before=send(h,question)
    assert.match(before,/海风影展/)
    assert.match(before,/银奖/)
    assert.doesNotMatch(before,/摄影比赛获奖|照片参展|cueBasis/)
    const prior=h.core.listFacts().find(row=>row.text.includes('投稿'))
    const result=h.core.listFacts().find(row=>row.text.includes('银奖'))
    assert.doesNotMatch(result.text,/海风影展/)
    if(action==='拆分') h.ctx.get('ondra-memory-graph').events.detach(result.id)
    else if(action==='改口') h.core.revise(prior.id,'我没去参展。')
    else if(action==='撤回') h.core.forget(prior.id,'撤回',{confirm:'forget',withdrawal:true})
    else h.core.seal(prior.id)
    assert.doesNotMatch(send(h,question,{conversationId:'alias'}),/银奖|海风影展/,action)
    h.boot()
    assert.doesNotMatch(send(h,question),/银奖|海风影展/,action)
    const valid=send(h,'我拿银奖的事情呢？')
    assert.match(valid,/银奖/)
    assert.doesNotMatch(valid,/海风影展|白榆湾/)
  }
})

test('同一条消息倒序提炼也按原话排列。重复宣布银奖不增添结局，重审后同奖则另记',async t=>{
  const first='我报名了白榆湾摄影大赛。', middle='初审入围了！', last='我拿到银奖了。'
  const again='评委会重新评审了。'
  const h=pipeline(t,{batchSize:1,setup:conversation,complete:(q,i)=>{
    const ref=i===1?'N1':refFor(q,'白榆湾')
    const result=episode(last,'用户拿到银奖。',ref,'result')
    if (i===1) return {facts:[result,episode(middle,middle,ref,'milestone'),episode(first,first,ref,'open')]}
    return {facts:i===3?[result,episode(again,again,ref,'reopen')]:[result]}
  }})
  await h.say(first+middle+last)
  const stages=()=>eventsOf(h)[0].items.map(item=>item.stage)
  assert.deepEqual(stages(),['open','milestone','result'])
  await h.say(last)
  assert.equal(h.core.countFacts(),3)
  assert.equal(send(h,narrative).match(/银奖/gu)?.length,1)
  await h.say(again+last)
  h.boot()
  assert.deepEqual(stages(),['open','milestone','past','reopen','result'])
  const result=eventsOf(h)[0].result.row
  h.core.seal(result.id)
  assert.equal(eventsOf(h)[0].result,undefined)
  const pending=send(h,contestQuestion)
  assert.match(pending,/结局未核实/)
  assert.doesNotMatch(pending,/银奖/)
})

test('旧单主键事件成员表在 ensure 重启时迁移为复合主键，保留成员行与标注并重建视图', t => {
  const db = new DatabaseSync(':memory:')
  const store = new SqliteStore(db, ':memory:', ':memory:', {}, true)
  t.after(() => store.close())
  store.exec(`
create table memory_link (
  id text primary key not null, from_id text not null, to_id text not null,
  relation text not null, weight real not null, hits integer not null,
  last_fired_at integer not null, decayed_at integer not null,
  created_at integer not null, approved integer not null, surreal integer not null
) strict;
create table memory_event_member (
  fact_id text primary key not null, version_id text not null, event_id text not null,
  owner_key text not null, session_id text not null, stage text not null,
  at integer not null, ordinal integer not null, annotations text
) strict;
create view v_event_members as
select fact_id, version_id, event_id, owner_key, session_id, stage, at, ordinal
  from memory_event_member;
create view v_event_member_annotations as
select fact_id, annotations from memory_event_member;
insert into memory_event_member values
  ('f1','v1','event-1','alice','s1','open',100,0,'{"kind":"report"}'),
  ('f2','v2','event-1','alice','s1','result',200,1,null);
`)
  const warnings = []
  const log = { info() {}, warn(...args) { warnings.push(args.join(' ')) } }
  const core = new MemoryRepository(store, memorySettings({}), log, () => 1000, {
    activePersona: () => 'alice', poolOf: () => undefined, pinned: () => false,
  })
  assert.deepEqual(core.ensure(), [])
  const viewSql = store.raw.get("SELECT sql FROM sqlite_master WHERE type = 'view' AND name = 'v_event_members'").sql
  assert.match(viewSql, /is_primary/)
  assert.equal(store.raw.all('PRAGMA table_info("memory_event_member")').filter(row => Number(row.pk) > 0).map(row => row.name).join(','), 'fact_id')
  const events = new EventDirectory(store, core, log, true)
  assert.equal(events.ready, true)
  assert.equal(events.annotationsEnabled, true)
  assert.deepEqual(
    store.raw.all('PRAGMA table_info("memory_event_member")').filter(row => Number(row.pk) > 0).sort((a,b) => a.pk - b.pk).map(row => row.name),
    ['fact_id', 'event_id'],
  )
  const rows = store.select('memory_event_member').sort((a,b) => a.fact_id.localeCompare(b.fact_id))
  assert.deepEqual(rows.map(row => ({
    fact: row.fact_id, event: row.event_id, version: row.version_id, owner: row.owner_key,
    session: row.session_id, stage: row.stage, at: row.at, ordinal: row.ordinal,
    primary: row.is_primary, annotations: row.annotations,
  })), [
    { fact: 'f1', event: 'event-1', version: 'v1', owner: 'alice', session: 's1', stage: 'open', at: 100, ordinal: 0, primary: 1, annotations: '{"kind":"report"}' },
    { fact: 'f2', event: 'event-1', version: 'v2', owner: 'alice', session: 's1', stage: 'result', at: 200, ordinal: 1, primary: 1, annotations: null },
  ])
  const viewRows = store.raw.all('select * from v_event_members order by fact_id')
  assert.equal(viewRows.length, 2)
  assert.ok(viewRows.every(row => row.is_primary === 1))
  store.upsert('memory_event_member', { fact_id: 'f1', event_id: 'event-2', version_id: 'v1', owner_key: 'alice',
    session_id: 's1', stage: 'step', at: 150, ordinal: 0, is_primary: 0, annotations: null })
  assert.deepEqual(events.membersOf('f1').map(row => row.event_id), ['event-1', 'event-2'])
  assert.equal(events.primaryOf('f1').event_id, 'event-1')
  assert.deepEqual(warnings, [])
})

test('旧表缺列或有多余列时迁移失败保留旧表并如实降级，不写半截', t => {
  for (const mode of ['缺列', '多余列']) {
    const db = new DatabaseSync(':memory:')
    const store = new SqliteStore(db, ':memory:', ':memory:', {}, true)
    t.after(() => store.close())
    if (mode === '缺列') {
      store.exec(`create table memory_event_member (
        fact_id text primary key not null, event_id text not null, stage text not null
      ) strict; insert into memory_event_member values ('f1','event-1','open');`)
    } else {
      store.exec(`create table memory_event_member (
        fact_id text primary key not null, version_id text not null, event_id text not null,
        owner_key text not null, session_id text not null, stage text not null,
        at integer not null, ordinal integer not null, future_col text
      ) strict; insert into memory_event_member values ('f1','v1','event-1','alice','s1','open',100,0,'x');`)
    }
    const warnings = []
    const events = new EventDirectory(store, { ownerKey: 'alice' }, { warn(...args) { warnings.push(args.join(' ')) } }, false)
    assert.equal(events.ready, false, mode)
    assert.deepEqual(events.membersOf('f1'), [])
    assert.equal(events.attach([{ id: 'f1', event: { ref: 'N1', stage: 'step', targets: [] } }], 200), false)
    assert.equal(store.raw.all('PRAGMA table_info("memory_event_member")').filter(row => Number(row.pk) > 0).map(row => row.name).join(','), 'fact_id')
    assert.equal(store.count('memory_event_member'), 1)
    assert.ok(warnings.some(w => w.includes('保留旧表') || w.includes('暂不可用')), mode + ' ' + warnings.join('|'))
  }
})

test('同一事实加入两个事件，阶段与顺序独立，标注只跟主事件成员', async t => {
  const { h, shared, bayEvent, songEvent } = await multiMembership(t, {
    eventAnnotations: true, primary: '松涛', primaryStage: 'milestone', alsoStage: 'step',
    net: ({ bay }) => ({ focus: '老街夜景', context: '白榆湾', alsoIn: bay }),
  })
  assert.notEqual(bayEvent, songEvent)
  const rows = h.store.select('memory_event_member', { where: [{ column: 'fact_id', op: 'eq', value: shared.id }] })
  assert.equal(rows.length, 2)
  const primary = rows.find(row => row.is_primary === 1)
  const other = rows.find(row => row.is_primary === 0)
  assert.ok(primary && other)
  assert.equal(primary.event_id, songEvent)
  assert.equal(primary.stage, 'milestone')
  assert.equal(other.event_id, bayEvent)
  assert.equal(other.stage, 'step')
  assert.equal(primary.version_id, other.version_id)
  assert.equal(primary.at, other.at)
  assert.equal(primary.owner_key, 'alice')
  assert.equal(other.owner_key, 'alice')
  assert.match(primary.annotations, /during|白榆湾/)
  assert.equal(other.annotations, null)
  assert.doesNotMatch(JSON.stringify(h.store.select('memory_event_member')), /老街|夜景|松涛|白榆湾/)
  // 召回索引按主事件确定性分组，不因同一事实多行随机。
  const groups = eventsOf(h)
  assert.equal(groups.length, 2)
  assert.equal(groups.find(g => g.id === songEvent).items.length, 2)
  assert.equal(groups.find(g => g.id === bayEvent).items.length, 1)
  assert.equal(groups.find(g => g.id === songEvent).items.find(item => item.row.id === shared.id).stage, 'milestone')
  // 隐私边界：换角色、换会话都取不到这两场活动和共享记忆。
  h.select('bob')
  assert.equal(send(h, '两场摄影大赛我都交了什么？'), '')
  h.select('alice')
  assert.equal(send(h, '两场摄影大赛我都交了什么？', { conversationId: 'other' }), '')
  assert.equal(h.core.countFacts(), 3)
})

test('新结果只调整本事件的旧结果，不改同一事实在其他事件的成员；pastResults 按主事件判定', async t => {
  const h = pipeline(t, { batchSize: 1, setup: env => conversation(env, { eventAnnotations: false }), complete: (q, i) => {
    if (i === 1) return { facts: [episode('我报名了白榆湾摄影大赛。', '用户报名了白榆湾摄影大赛。', 'N1', 'open')] }
    if (i === 2) return { facts: [episode('我报名了松涛摄影大赛。', '用户报名了松涛摄影大赛。', 'N1', 'open')] }
    const { bay, song } = refsOf(q)
    if (i === 3) return { facts: [episode('白榆湾公布成绩，我拿了银奖。', '白榆湾公布成绩，我拿了银奖。', bay, 'result', {
      event: { ref: bay, stage: 'result', also: [{ ref: song, stage: 'step' }] },
    })] }
    if (i === 4) return { facts: [episode('白榆湾通知重新评审。', '白榆湾通知重新评审。', bay, 'reopen')] }
    return { facts: [episode('白榆湾重新评审后我拿到金奖。', '白榆湾重新评审后我拿到金奖。', bay, 'result')] }
  } })
  await h.say('我报名了白榆湾摄影大赛。')
  await h.say('我报名了松涛摄影大赛。')
  await h.say('白榆湾公布成绩，我拿了银奖。')
  await h.say('白榆湾通知重新评审。')
  await h.say('白榆湾重新评审后我拿到金奖。')
  h.boot()
  const find = key => h.core.listFacts().find(row => row.text.includes(key))
  const silver = find('银奖'), review = find('重新评审。'), gold = find('金奖')
  const rowsOf = id => h.store.select('memory_event_member', { where: [{ column: 'fact_id', op: 'eq', value: id }] })
  const silverRows = rowsOf(silver.id)
  assert.equal(silverRows.length, 2)
  assert.equal(silverRows.find(row => row.stage === 'past')?.is_primary, 1)
  assert.equal(silverRows.find(row => row.stage === 'step')?.is_primary, 0)
  assert.equal(rowsOf(review.id).length, 1)
  assert.equal(rowsOf(review.id)[0].stage, 'reopen')
  assert.equal(rowsOf(gold.id).length, 1)
  assert.equal(rowsOf(gold.id)[0].stage, 'result')
  // 主事件成员是 past 时会被挡住；同一事实在别的事件里仍是 past、主事件是 result 时不误挡。
  const graphService = h.ctx.get('ondra-memory-graph')
  const silverPrimary = silverRows.find(row => row.is_primary === 1)
  const rowFor = (id, version) => ({ kind: 'episode', scope: 'private', ownerKey: 'alice', id, searchSources: { eventSource: { version } } })
  assert.equal(graphService.events.pastResults([rowFor(silver.id, silverPrimary.version_id)]).has(silver.id), true)
  const goldRow = rowsOf(gold.id)[0]
  h.store.upsert('memory_event_member', { fact_id: gold.id, event_id: 'event-other', version_id: goldRow.version_id,
    owner_key: 'alice', session_id: 'room', stage: 'past', at: goldRow.at, ordinal: 0, is_primary: 0 })
  assert.equal(graphService.events.pastResults([rowFor(gold.id, goldRow.version_id)]).has(gold.id), false)
  assert.match(send(h, '白榆湾最后怎么样了？'), /金奖/)
  assert.doesNotMatch(send(h, '白榆湾最后怎么样了？', { conversationId: 'again' }), /银奖/)
})

test('改口、撤回与拆出清理同一事实的全部事件归属，不影响其他成员', async t => {
  for (const action of ['改口', '撤回', '拆出']) {
    const { h, shared } = await multiMembership(t, { eventAnnotations: false })
    assert.equal(h.store.count('memory_event_member'), 4)
    if (action === '改口') h.core.revise(shared.id, '那组照片是朋友交的。')
    if (action === '撤回') h.core.forget(shared.id, '撤回', { confirm: 'forget', withdrawal: true })
    if (action === '拆出') assert.equal(h.ctx.get('ondra-memory-graph').events.detach(shared.id), true)
    const rows = h.store.select('memory_event_member', { where: [{ column: 'fact_id', op: 'eq', value: shared.id }] })
    assert.equal(rows.length, 0, action)
    assert.equal(h.store.count('memory_event_member'), 2, action)
    h.boot()
    assert.equal(h.store.count('memory_event_member'), 2, action)
  }
})

test('attach 支持把已有事实加入第二个事件，版本不符时整组不写', async t => {
  const h = pipeline(t, { batchSize: 1, setup, complete: (q, i) => i === 1
    ? { facts: [episode('我报名了白榆湾摄影大赛。', '用户报名了白榆湾摄影大赛。', 'N1', 'open')] }
    : i === 2
    ? { facts: [episode('我报名了松涛摄影大赛。', '用户报名了松涛摄影大赛。', 'N1', 'open')] }
    : { facts: [] } })
  await h.say('我报名了白榆湾摄影大赛。')
  await h.say('我报名了松涛摄影大赛。')
  h.boot()
  const graphService = h.ctx.get('ondra-memory-graph')
  const bay = h.core.listFacts().find(row => row.text.includes('白榆湾'))
  const song = h.core.listFacts().find(row => row.text.includes('松涛'))
  const rowsOf = id => h.store.select('memory_event_member', { where: [{ column: 'fact_id', op: 'eq', value: id }] })
  const bayRow = rowsOf(bay.id)[0], songRow = rowsOf(song.id)[0]
  const at = h.now()
  const before = JSON.stringify(h.store.select('memory_event_member'))
  assert.equal(graphService.events.attach([{ id: bay.id, event: {
    line: 0, offset: 0, stage: 'milestone',
    targets: [{ groupId: songRow.event_id, basis: [{ id: song.id, version: 'wrong-version', eventId: songRow.event_id, witness: false }] }],
  } }], at), false)
  assert.equal(JSON.stringify(h.store.select('memory_event_member')), before)
  assert.equal(graphService.events.attach([{ id: bay.id, event: {
    line: 0, offset: 0, stage: 'milestone',
    targets: [{ groupId: songRow.event_id, basis: [{ id: song.id, version: songRow.version_id, eventId: songRow.event_id, witness: false }] }],
  } }], at), true)
  const rows = rowsOf(bay.id)
  assert.equal(rows.length, 2)
  const primary = rows.find(row => row.is_primary === 1), other = rows.find(row => row.is_primary === 0)
  assert.equal(primary.event_id, bayRow.event_id)
  assert.equal(primary.stage, 'open')
  assert.equal(other.event_id, songRow.event_id)
  assert.equal(other.stage, 'milestone')
  assert.equal(other.ordinal, 0)
  h.boot()
  assert.equal(rowsOf(bay.id).length, 2)
})
