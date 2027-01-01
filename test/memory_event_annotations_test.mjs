import assert from 'node:assert/strict'
import {test} from 'node:test'
import {readFileSync} from 'node:fs'
import {pipeline,candidate} from './support/memory_pipeline.mjs'
import {conversation,send,sendBatch} from './support/memory_conversation.mjs'

// 同一组六句虚构对话的两份真实提炼回执。只保留模型给出的 facts，不访问网络。
const photo = JSON.parse(readFileSync(new URL('./support/event_annotations_photo.json',import.meta.url)))
const outcome = '摄影比赛最后什么结果？'
const contest = '从头讲讲摄影比赛的经过'
const fight = '摄影比赛时我和小林吵架，后来怎么样了？'
const history = '从头讲讲我和小林的相处经过'
const recent = '上次我说小林怎么样了？'
const table = 'memory_event_member'
const rowsOf=(h,id)=>h.store.select(table,{where:[{column:'fact_id',op:'eq',value:id}]})
const primaryOf=(h,id)=>rowsOf(h,id).find(row=>Number(row.is_primary??1)===1)??rowsOf(h,id)[0]
const graphOf = h=>h.ctx.get('ondra-memory-graph')
const ledgerOf = h=>h.ctx.get('ondra-inject-dedupe')
const labels = (h,batch)=>batch.ids.map(key=>h.ids.indexOf(key.slice(4)))
const phase = (text,i,ref,stage,net,fields={})=>candidate(text,text,i,{purpose:'episode',event:{ref,stage},net,...fields})

function fixture(t,complete=()=>({facts:photo.annotated}),size=6,flags={eventAnnotations:true},recall={}) {
  const h = pipeline(t,{batchSize:size,setup:a=>conversation(a,flags,recall),complete})
  t.mock.method(Date,'now',h.now)
  h.ids = []
  h.flags = flags
  return h
}

async function write(h,lines=photo.annotated.map(f=>f.evidence[0].quote),room='room') {
  const raw = []
  for (const line of lines) raw.push((await h.say(line,undefined,room)).rawId)
  const facts = h.core.listFacts()
  const ids = raw.map(id=>facts.find(f=>f.sourceRawId===id)?.id)
  assert.ok(ids.every(Boolean),JSON.stringify({ids,warnings:h.warnings}))
  h.ids.push(...ids)
  return ids
}

function ask(h,query,opts={}) {
  ledgerOf(h).release('manual',opts.conversationId ?? 'room')
  return sendBatch(h,query,opts)
}

test('一条记忆兼作比赛插曲和争执开端。两种结局、长期相处和最近提及使用同一个聊天入口',async t=>{
  const h = fixture(t)
  await write(h)
  assert.match(h.requests[0].system,/同一条经历只写一次/)
  assert.equal(h.store.count(table),6)
  assert.equal(h.core.listFacts().length,6)
  const saved = h.store.select(table)
  assert.doesNotMatch(JSON.stringify(saved),/小林|摄影比赛|吵架|银奖/)
  h.boot()
  for (const [query,want] of [[outcome,[0,2]],[contest,[0,1,2]],[fight,[1,3]],[history,[1,3,4,5]],
    [recent,[5]],['我和小林为什么闹翻？',[4]]]) {
    const batch=ask(h,query)
    assert.deepEqual(labels(h,batch),want,batch.text)
    assert.equal(new Set(batch.keys).size,want.length)
    if (query===contest) assert.match(batch.text,/期间发生/)
    if (query===history) {
      assert.match(batch.text,/按讲述顺序/)
      assert.doesNotMatch(batch.text,/同一件事/)
      assert.equal(send(h,'那后来呢？'),'')
    }
    if (query===recent) assert.match(batch.text,/不代表现状/)
  }
  assert.equal(h.requests.length,1)
  assert.deepEqual(h.store.select(table),saved)
  assert.equal(h.store.count('memory_link'),0)
  assert.equal(ask(h,history,{budgetChars:1}).text,'')
  assert.doesNotMatch(ask(h,history,{userTurn:false}).text,/按讲述顺序/)
  assert.doesNotMatch(h.ctx.get('ondra-prompt-inject').render({query:history,at:h.now()}).text,/按讲述顺序/)
})

test('原有联想独立强化、扩散、衰减和剪枝。语义标注不能给没命中的插曲开一条新路',async t=>{
  const h=fixture(t)
  const ids=await write(h)
  const graph=graphOf(h)
  const link=(a,b,relation)=>graph.link({from:ids[a],to:ids[b],relation,at:h.now()}).edge
  const first=link(0,1,'same_topic')
  const strong=link(1,0,'same_topic')
  assert.ok(strong.weight>first.weight)
  assert.equal(strong.id,first.id)
  link(0,4,'cooccur')
  link(0,5,'surreal')
  const neighbors=()=>graph.diffuse([ids[0]],{maxRings:1,minWeight:0.4}).rings.flatMap(r=>r.items.map(x=>x.id))
  assert.deepEqual(neighbors(),[ids[1]])
  const before=h.store.select('memory_link')
  assert.deepEqual(labels(h,ask(h,outcome)),[0,2])
  assert.deepEqual(labels(h,ask(h,fight)),[1,3])
  assert.deepEqual(h.store.select('memory_link'),before)
  assert.equal(graph.decay(h.now()+90*86400000),3)
  assert.deepEqual(neighbors(),[])
  graph.decay(h.now()+540*86400000)
  assert.ok(graph.prune(h.now()+540*86400000)>0)
  assert.equal(graph.edgeOf(ids[0],ids[1],'same_topic').weight,0.01)
  assert.equal(graph.unlink(ids[0],ids[1]),1)
  assert.deepEqual(labels(h,ask(h,outcome)),[0,2])
  // 纯追问只命中上轮的主事件。即使另有清晰的交叉归属，也不能顺着标注扩散。
  assert.doesNotMatch(send(h,'从头讲讲'),/小林|吵架|闹翻|来往/)
  assert.deepEqual(labels(h,ask(h,contest)),[0,1,2])
  assert.deepEqual(neighbors(),[])
})

test('旧库默认无标注。开启后不重提炼、不更改原归属。分组有歧义时并列原话，旧结论不可孤立出现',async t=>{
  const h=fixture(t,()=>({facts:photo.original}),6,{})
  const ids=await write(h)
  assert.doesNotMatch(h.requests[0].system,/同一条经历只写一次/)
  assert.equal(Object.hasOwn(primaryOf(h,ids[1]),'annotations'),false)
  const prior=h.store.select(table).map(row=>({...row}))
  // 旧版把争执记成了比赛的一步。默认检索也要保留小林的独立命中，
  // 不能把比赛的奖项当作争执结局，更不能把已失效的和好当作现状。
  const ordinary=ask(h,fight)
  assert.deepEqual(new Set(labels(h,ordinary)),new Set([0,1,2,4,5]))
  assert.doesNotMatch(ordinary.text,/同一件事|互相道歉/)
  assert.equal(send(h,'那后来呢？'),'')
  h.flags.eventAnnotations=true
  h.boot()
  const current=ask(h,fight)
  assert.deepEqual(labels(h,current),[1,3,4,5],current.text)
  assert.match(current.text,/不同提及.*此前的结果/)
  assert.doesNotMatch(current.text,/银奖|同一件事/)
  assert.deepEqual(labels(h,ask(h,history)),[1,3,4,5])
  assert.deepEqual(h.store.select(table).map(({annotations,...m})=>m),prior)
  assert.equal(h.requests.length,1)
  h.core.seal(ids[4])
  h.core.seal(ids[5])
  h.boot()
  assert.doesNotMatch(ask(h,fight).text,/互相道歉|不再和小林来往/)
})

test('停用不破坏主事件。改口、拆出、撤回均使原版标注失效，再启用不能复用旧归属',async t=>{
  for (const action of ['拆出','改口','撤回']) {
    const h=fixture(t)
    const ids=await write(h)
    assert.match(ask(h,contest).text,/期间发生/)
    h.flags.eventAnnotations=false
    h.boot()
    assert.doesNotMatch(ask(h,contest).text,/期间发生/)
    assert.match(ask(h,fight).text,/和好/)
    if (action==='拆出') assert.ok(graphOf(h).events.detach(ids[1]))
    if (action==='改口') h.core.revise(ids[1],'和我吵架的是其他人。')
    if (action==='撤回') h.core.forget(ids[1],'撤回',{confirm:'forget',withdrawal:true})
    assert.equal(rowsOf(h,ids[1]).length,0)
    h.flags.eventAnnotations=true
    h.boot()
    assert.doesNotMatch(ask(h,contest).text,/期间发生/,action)
    if (action==='撤回') assert.doesNotMatch(ask(h,history).text,/吵架/)
  }
})

test('封存、转入海马体、失效引文、淡忘与损坏的标注不能提供新联系',async t=>{
  for (const action of ['封存','海马体','失效','淡忘','损坏','伪造']) {
    const h=fixture(t)
    const ids=await write(h)
    const id=ids[1]
    if (action==='封存') h.core.seal(id)
    if (action==='海马体') h.ctx.get('ondra-memory-pool').reassign(id,'hippocampus','待核对')
    if (action==='失效') h.store.update('memory_raw',{id:h.core.getFact(id).sourceRawId},{redacted:1})
    if (action==='淡忘') h.core.scoreForFact=row=>({score:row.id===id?0.1:1})
    if (action==='损坏') h.store.update(table,{fact_id:id,event_id:primaryOf(h,id).event_id},{annotations:'{not json'})
    if (action==='伪造') {
      const data=JSON.parse(primaryOf(h,id).annotations)
      data.during[0].ref.version='old-version'
      h.store.update(table,{fact_id:id,event_id:primaryOf(h,id).event_id},{annotations:JSON.stringify(data)})
    }
    // 刚写下的经历由内核保留完整细节。跨过保护期再压低清晰度。
    const opts=action==='淡忘'?{at:h.now()+10*86400000}:{}
    const result=ask(h,contest,opts)
    assert.doesNotMatch(result.text,/期间发生/,action)
    assert.match(result.text,/银奖/,action)
    if (['损坏','伪造'].includes(action)) assert.match(ask(h,fight).text,/互相道歉/,action)
    else {
      assert.doesNotMatch(result.text,/小林|吵架/,action)
      assert.doesNotMatch(ask(h,history,opts).text,/吵架/,action)
    }
  }
})

test('一个当事经历可属于两项活动，重复标注不重复注入，不借用任一活动的结局',async t=>{
  const lines=['我报名了春游节。','我开始筹备爱心义卖。','春游节的爱心义卖期间我和方宁拌嘴了。',
    '春游节圆满结束。','爱心义卖筹到五百元。','我和方宁已经和好了。']
  const refs=[['N1','open'],['N2','open'],['N3','open'],['N1','result'],['N2','result'],['N3','result']]
  const alsoIn=[{ref:'N1',context:'春游节',stage:'result'},{ref:'N2',context:'爱心义卖'},
    {ref:'N2',context:'爱心义卖'},{ref:'N3',context:'拌嘴'}]
  const h=fixture(t,()=>({facts:lines.map((s,i)=>phase(s,i,...refs[i],i===2?{alsoIn,focus:'拌嘴',peer:['p','方宁']}:{}))}))
  await write(h,lines)
  h.boot()
  for (const [name,start,end] of [['春游节',0,3],['爱心义卖',1,4]]) {
    const body=ask(h,'从头讲讲'+name+'的经过')
    assert.deepEqual(labels(h,body),[start,2,end],body.text)
    assert.deepEqual(labels(h,ask(h,name+'最后什么结果？')),[start,end])
  }
  assert.deepEqual(labels(h,ask(h,'我和方宁拌嘴后来怎么样了？')),[2,5])
})

test('跨批同名只在提炼见到并明确引用同一人时合用。身份依据消失后不借名串联',async t=>{
  const lines=['我和阿檬在海边吵架了。','我和阿檬在海边互相道歉，和好了。',
    '我和阿檬因为账单又闹翻了。','我决定不再和阿檬一起租房。']
  const query='我和阿檬的关系是怎么变的？'
  for (const use of ['明确','同名','伪造']) {
    let reference
    const h=fixture(t,(q,n)=>{
      if (n===2) reference=q.messages[0].content.split('\n').find(l=>/^R[1-4] .*阿檬/u.test(l))?.split(' ')[0]
      const peerRef=use==='明确'?reference:use==='伪造'?'R9':undefined
      return {facts:lines.slice(2*n-2,2*n).map((line,i)=>phase(line,i,'N1',i?'result':'open',
        {peer:['p1','阿檬'],change:true,peerRef:i?undefined:peerRef}))}
    },2)
    await write(h,lines.slice(0,2))
    h.boot()
    await write(h,lines.slice(2))
    assert.ok(reference,h.requests[1].messages[0].content)
    h.boot()
    const result=ask(h,query)
    if (use==='明确') {
      assert.match(result.text,/按讲述顺序/)
      assert.deepEqual(labels(h,result),[0,1,2,3])
      const linked=JSON.parse(primaryOf(h,h.ids[2]).annotations).prior
      h.core.seal(linked.id)
      h.boot()
      assert.doesNotMatch(ask(h,query).text,/按讲述顺序/)
    } else assert.doesNotMatch(result.text,/按讲述顺序|最近提及/)
    assert.equal(h.requests.length,2)
  }
})

test('同名、亲属、第三人和猜测不能变成用户与本人的相处史',async t=>{
  const lines=['我和小夏一起读书。','我和小夏一起工作。','我和小夏的妹妹去跑步。',
    '小夏和小周吵架了。','我猜我和小夏可能要绝交了。','我和小夏雨各自搬走了。']
  const h=fixture(t,()=>({facts:lines.map((line,i)=>phase(line,i,'N'+(i+1),'open',{
    peer:[i===1?'other':'p1',i===5?'小夏雨':'小夏'],kind:i===4?'guess':'report',change:true,
  }))}))
  const ids=await write(h,lines)
  for (const i of [2,3]) assert.equal(primaryOf(h,ids[i])?.annotations,null)
  for (const q of ['我和小夏的相处经过','我和小夏的哥哥的相处经过','小夏和小周的相处经过','上次我说小夏怎么样了？'])
    assert.doesNotMatch(ask(h,q).text,/按讲述顺序|最近提及/,q)
  assert.doesNotMatch(ask(h,'我和小夏雨的相处经过').text,/按讲述顺序.*一起读书/)
})

test('同库五个角色、相同会话与人物名字。只按当前身份的命中组织，换会话不可用',async t=>{
  const h=fixture(t)
  const actors=['alice','bob','cathy','dana','eve']
  const ids=[]
  for (const actor of actors) {
    h.select(actor)
    ids.push(await write(h))
  }
  assert.equal(h.store.count(table),30)
  h.boot()
  for (const i of [0,1,2,3,4,2,4,1,0,3]) {
    h.select(actors[i])
    const expected=list=>list.map(k=>'mem:'+ids[i][k])
    assert.deepEqual(ask(h,contest).ids,expected([0,1,2]))
    assert.deepEqual(ask(h,history).ids,expected([1,3,4,5]))
    assert.deepEqual(ask(h,recent).ids,expected([5]))
    assert.equal(ask(h,history,{conversationId:'other'}).text,'')
  }
  assert.equal(h.requests.length,5)
})

test('同一人物跨四个事件回顾保留三组完整起止，代词结局仍可由主事件找回',async t=>{
  const actions=[['为选曲争论','把歌选好了'],['为车票拌嘴','把票退了'],['为排练迟到吵架','互相道歉了'],['为话筒闹翻','决定分开演出']]
  const lines=actions.flatMap(pair=>pair.map(action=>'我跟楚晴'+action+'。'))
  const h=fixture(t,()=>({facts:lines.map((text,i)=>phase(text,i,'N'+(1+Math.floor(i/2)),i%2?'result':'open',
    {peer:['p1','楚晴'],change:true}))}),lines.length)
  await write(h,lines)
  const history=ask(h,'我跟楚晴的关系是怎么变的？')
  assert.deepEqual(labels(h,history),[0,1,4,5,6,7],history.text)
  const short=['我和阿明在公园争执了。','后来我们互相道歉了。']
  const other=fixture(t,()=>({facts:short.map((line,i)=>phase(line,i,'N1',i?'result':'open',i?{}:{peer:['p1','阿明']}))}),2)
  await write(other,short)
  assert.match(ask(other,'从头讲讲我和阿明的相处经过').text,/互相道歉/)
})

test('提炼时的交叉归属绑定旧事件的实际版本。提炼期间改口不会让旧资料继续作证',async t=>{
  for (const revise of [false,true]) {
    const lines=['我开始准备滨江夜跑。','滨江夜跑时我和乐乐起了争执。']
    const h=fixture(t,(q,n)=>{
      if (n===1) return {facts:[phase(lines[0],0,'N1','open',{focus:'滨江夜跑'})]}
      const ref=q.messages[0].content.split('\n').find(line=>/^R\d .*滨江夜跑/u.test(line))?.split(' ')[0]
      if (revise) h.core.revise(h.ids[0],'那是我朋友参加的活动。')
      return {facts:[phase(lines[1],0,'N1','open',{peer:['p1','乐乐'],focus:'争执',context:'滨江夜跑',alsoIn:ref})]}
    },1)
    await write(h,lines.slice(0,1))
    await write(h,lines.slice(1))
    h.boot()
    assert.match(h.requests[1].messages[0].content,/^R\d .*滨江夜跑/m)
    const context=ask(h,'从头讲讲滨江夜跑的经过').text
    assert.equal(context.includes('期间发生'),!revise,context)
    if (revise) assert.doesNotMatch(context,/我开始准备/)
  }
})

test('主动补查仍按最终行号展开主事件，不能从插曲进入争执，也不能从相处史进入任一事件',async t=>{
  const h=fixture(t,undefined,6,undefined,{assistedRecall:'search'})
  await write(h)
  const caller={sessionId:'room',personaId:'alice'}
  function prepare(query) {
    const ledger=ledgerOf(h)
    ledger.release('manual',caller.sessionId)
    const batch=ledger.begin({query,at:h.now(),conversationId:caller.sessionId})
    const context=ledger.recallContext(caller.sessionId)
    const service=h.ctx.get('ondra-memory-recall')
    const turn=service.openRecallTurn(caller,()=>true,context?.references)
    const refs=turn.toolFor({parameters:{properties:{}}}).parameters.properties.ref?.enum
    return {batch,turn,refs}
  }
  const first=prepare(contest)
  assert.deepEqual(first.refs,['A1','A3'],first.batch.text)
  assert.equal(first.turn.read({scope:'expand',ref:'A2'}).ok,false)
  const next=prepare(contest)
  const result=next.turn.read({scope:'expand',ref:'A3'})
  assert.match(result.text,/银奖/)
  assert.doesNotMatch(result.text,/吵架|和好/)
  const multi=prepare(history)
  assert.match(multi.batch.text,/按讲述顺序/)
  assert.equal(multi.refs,undefined)
  ledgerOf(h).discard(multi.batch.batchId)
})
