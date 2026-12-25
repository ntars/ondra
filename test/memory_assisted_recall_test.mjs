import assert from 'node:assert/strict'
import {test} from 'node:test'
import {pipeline, candidate} from './support/memory_pipeline.mjs'
import {apply as graph} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/index.js'
import {apply as pool} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-pool/lib/index.js'
import {RecallRepository} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/service.js'
import {completeConfig} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/settings.js'
import {projectWithdrawals} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/dispatch-withdrawals.js'

const caller={sessionId:'room',personaId:'alice'}
const setup=({ctx})=>{graph(ctx,{});pool(ctx,{})}
const lookup=(h,assistedRecall='search',flags={})=>new RecallRepository(
  h.core,h.ctx.get('ondra-memory-graph'),undefined,undefined,completeConfig({assistedRecall,...flags}),
  {warn:()=>{}},h.now)
const start=(service,owner=caller)=>service.openRecallTurn(owner,()=>true)
const search=(...terms)=>({scope:'search',terms})
function remember(h, text, {sessionId='room',role='user',quote=text,at=h.now(),scope='private',...options}={}) {
  const raw=h.core.appendTurn({text:quote,role,at,turnId:'u'+h.core.countFacts(),meta:{historyOwner:{...caller,sessionId}}})
  return h.core.addFact({by:'model',category:'event',kind:'episode',subject:'user',text,scope,rawId:raw.id,at,...options,
    evidence:[{rawId:raw.id,quote,source:role==='user'?'USER':'SELF'}]})
}

test('换词查到入职，归档、错会话、无出处和非本人原话不越权。只读查找不改变冷却和存档',t=>{
  const h=pipeline(t,{setup})
  remember(h,'用户办理入职手续，领到了工牌')
  remember(h,'入职体检在影院',{sessionId:'elsewhere'})
  h.core.addFact({text:'入职资料在附件',scope:'private',by:'model'})
  const saved=h.core.listFacts()
  const service=lookup(h,'search')
  assert.equal(service.search({text:'后来第一天上班怎么样？'}).hits.length,0)
  const before=service.lastHitIds
  const turn=start(service)
  const found=turn.read(search('报到','入职'))
  assert.match(found.text,/工牌/)
  assert.doesNotMatch(found.text,/影院|附件/)
  assert.equal(turn.read(search('工牌')).ok,false)
  assert.equal(turn.read({scope:'expand',terms:['入职']}).ok,false)
  assert.equal(turn.confirmed,undefined)
  assert.equal(service.historyWindowState().hourlyUsed,1)
  assert.equal(start(service,{sessionId:'other',personaId:'alice'}).read(search('入职')).text,'')
  assert.equal(service.lastHitIds,before)
  assert.deepEqual(h.core.listFacts(),saved)
  assert.equal(start(lookup(h,'off')),undefined)
  assert.equal(start(lookup(h,'unexpected')),undefined)
  assert.equal(start(lookup(h,'verify',{enable:false})),undefined)
  assert.equal(start(lookup(h),{...caller,personaId:'bob'}),undefined)
})

test('补查不能借“第一天”的局部重合翻出“第一名”，一个无效短词不牵连同行有效检索词',t=>{
  const h=pipeline(t,{setup})
  remember(h,'蓝山登山比赛获得第一名')
  remember(h,'失而复得的车票夹找回了')
  const service=lookup(h,'search')
  assert.equal(start(service).read(search('第一天上班','出糗')).text,'')
  assert.match(start(service).read(search('丢','找回','票夹')).text,/车票夹/)
})

test('出站投影剔除旧版翻阅回执及其思考，同批其他工具和最终正文仍保持配对',()=>{
  const pair=[
    {role:'assistant',source:{replayState:'旧记录'},content:[
      {type:'reasoning',text:'敏感问题'},{type:'text',text:'查一下'},
      {type:'tool-call',id:'r',name:'read_history',arguments:'私密词'},
      {type:'tool-call',id:'x',name:'other',arguments:'保留'}]},
    {role:'tool',toolCallId:'r',content:[{type:'text',text:'旧回执'}]},
    {role:'tool',toolCallId:'x',content:[{type:'text',text:'普通工具'}]},
    {role:'assistant',source:{replayState:'旧思考'},content:[{type:'reasoning',text:'隐私'},{type:'text',text:'最终答复'}]},
  ]
  const projected=projectWithdrawals({messages:pair,desktopCall:{messages:pair}},[])
  for(const messages of [projected.messages,projected.desktopCall.messages]){
    assert.deepEqual(messages.map(x=>x.role),['assistant','tool','assistant'])
    assert.deepEqual(messages.map(x=>x.content),[[pair[0].content[3]],pair[2].content,[pair[3].content[1]]])
    assert.ok(!JSON.stringify(messages).includes('replayState'))
  }
  assert.equal(pair[0].content.length,4)
})

test('同一事件展开带回中段和最新重评。配额跨旧窗口共享，作废的结果不能单独翻出',async t=>{
  const lines=[
    ['我报名了南浦摄影大赛。','open'],['初审通过，补了肖像授权书。','milestone'],
    ['渡船那张拿了铜奖。','result'],['原来的成绩作废，等重新评审。','reopen']]
  const h=pipeline(t,{setup,batchSize:4,complete:()=>({facts:lines.map(([s,stage],i)=>
    candidate(s,s,i,{purpose:'episode',event:{ref:'N1',stage}}))})})
  for (const [s] of lines) await h.say(s)
  h.boot()
  const service=lookup(h,'verify',{historyWindow:true})
  const turn=start(service)
  const all=turn.read({scope:'expand',terms:['南浦']})
  assert.match(all.text,/南浦/)
  assert.match(all.text,/肖像授权书/)
  assert.match(all.text,/重评|重新评审/)
  assert.match(all.text,/此前结果.*铜奖/)
  assert.ok(all.chars<=800)
  assert.ok(turn.confirmed?.id)
  assert.equal(turn.read({scope:'current'}).ok,false)
  const window=start(service)
  assert.doesNotMatch(window.read({scope:'current'}).text,/铜奖/)
  assert.equal(window.read(search('南浦')).ok,false)
  assert.equal(service.historyWindowState().hourlyUsed,2)
  assert.match(start(service).read(search('渡船')).text,/重新评审/)
  assert.equal(start(service),undefined)
  assert.equal(service.historyWindowState().hourlyUsed,3)
})

test('旧授权只保留查记忆。即使是新鲜的重要记忆，也不能从前一句、引文、别名或检索提示猜出细节',t=>{
  const h=pipeline(t,{setup})
  h.core.appendTurn({text:'刚去书店买了新杂志。',turnId:'earlier',at:h.now()-5000,role:'user',meta:{historyOwner:caller}})
  const quote='阿渝跟我从小一起长大，那天还戴着鹅黄色的帽子。'
  const text='用户和朋友阿渝从小一起长大。'
  const row=remember(h,text,{quote,important:true,summary:'深秋相聚',structure:{purpose:'episode',cues:['青梅竹马']}})
  const service=lookup(h,'verify')
  assert.equal(service.settings.assistedRecall,'search')
  assert.equal(service.displayOf(row,h.now()).render,'F')
  // 先热身普通召回索引。其引文和提炼线索不能被模型反向探查。
  assert.ok(service.search({text:'鹅黄色'}).hits.some(x=>x.id===row.id))
  assert.ok(service.search({text:'青梅竹马'}).hits.some(x=>x.id===row.id))
  for (const ref of ['M1','A1',row.id]) {
    const turn=service.openRecallTurn(caller,()=>true,[row])
    assert.equal(turn.read({scope:'quote',ref}).ok,false)
  }
  assert.equal(service.historyWindowState().hourlyUsed,0)
  assert.equal(start(service).read(search('鹅黄色','杂志','青梅竹马')).text,'')
  assert.equal(start(service).read({scope:'expand',terms:['帽子','深秋']}).text,'')
  const visible=start(service).read(search('阿渝'))
  assert.equal(visible.items[0].text,text)
  assert.doesNotMatch(visible.text,/鹅黄|帽子|杂志|深秋|青梅竹马|原话|M1/)
  assert.equal(h.core.getRaw(row.sourceRawId).text,quote)
  assert.ok(service.search({text:'青梅竹马'}).hits.some(x=>x.id===row.id))
})

test('重复想到票夹也不能靠猜中已淡忘的地点重获细节，旧时间窗、补查和自动召回读同一档',t=>{
  const h=pipeline(t,{setup})
  const day=86400000
  const main='用户的票夹失而复得。', scene='取快递时发现。', detail='在南门外的梧桐桥边。'
  const row=remember(h,main+scene+detail,{at:h.now()-30*day,
    quote:'我丢的票夹在取快递时找回了，在南门外的梧桐桥边。',
    structure:{purpose:'episode',mainEnd:main.length,sceneEnd:main.length+scene.length,topic:[3,5]}})
  const saved=h.core.getFact(row.id)
  for(const [score,level,shown] of [[0.4,'S',main+scene],[0.25,'H',main],[0.15,'T','只记得聊过「票夹」']]){
    h.core.scoreForFact=()=>({score})
    const service=lookup(h,'search',{historyWindow:true})
    const hit=service.search({text:'票夹'}).hits[0]
    assert.equal(hit.render,level)
    assert.ok(hit.rendered.startsWith(shown))
    assert.equal(start(service).read(search('梧桐桥','桃花桥','细节有点模糊')).text,'')
    const result=start(service).read(search('票夹','梧桐桥'))
    if(level==='T')assert.equal(result.text,'')
    else assert.equal(result.items[0].text,hit.rendered)
    assert.equal(start(service).read({scope:'current'}).items[0].text,hit.rendered)
    assert.deepEqual(h.core.getFact(row.id),saved)
  }
})

test('只可展开本轮实际给出的事件，逐步遵守各自的清晰度，更新后旧凭据立即失效',async t=>{
  const lines=['我报名了白榆湾摄影大赛。','我拿银奖了。领奖地点是牡丹巷。']
  const h=pipeline(t,{setup,batchSize:2,complete:()=>({facts:[
    candidate(lines[0],lines[0],0,{purpose:'episode',event:{ref:'N1',stage:'open'}}),
    candidate('我拿银奖了。',lines[1],1,{purpose:'episode',detail:'领奖地点是牡丹巷。',event:{ref:'N1',stage:'result'}})
  ]})})
  for (const s of lines) await h.say(s)
  const service=lookup(h)
  const startRow=h.core.listFacts().find(r=>r.text.includes('白榆湾'))
  const end=h.core.listFacts().find(r=>r.text.includes('银奖'))
  h.core.scoreForFact=row=>({score:row.id===startRow.id?1:0.25})
  service.now=()=>h.now()+10*86400000
  const request={scope:'expand',ref:'A1'}
  assert.equal(start(service).read(request).ok,false)
  const ref={id:startRow.id,ownerKey:caller.personaId,revisions:startRow.revisions,ordered:true}
  const turn=service.openRecallTurn(caller,()=>true,[ref])
  const result=turn.read(request)
  assert.match(result.text,/银奖/)
  assert.doesNotMatch(result.text,/牡丹巷/)
  assert.equal(turn.confirmed.id,startRow.id)
  assert.equal(start(service).read({scope:'expand',terms:['牡丹巷']}).text,'')
  assert.equal(turn.valid(),true)
  h.core.seal(end.id)
  assert.equal(turn.valid(),false)
  assert.doesNotMatch(start(service).read({scope:'expand',terms:['白榆湾']}).text,/银奖/)
})

test('发出前复核补查和旧时间窗。凭据失效、撤回、更正、封存和换人都取消已取结果',t=>{
  for (const action of ['撤回','更正','封存','换人','原话撤回']) {
    const h=pipeline(t,{setup})
    const row=remember(h,'用户提到重新评审',{quote:'刚发通知，全部重新评审。'})
    const service=lookup(h,'search',{historyWindow:true})
    const turn=start(service), window=start(service)
    assert.match(turn.read(search('重新评审')).text,/重新评审/)
    assert.match(window.read({scope:'current'}).text,/重新评审/)
    assert.ok(turn.valid() && window.valid())
    if(action==='换人')h.select('bob')
    if(action==='封存')h.core.seal(row.id)
    if(action==='更正')h.core.revise(row.id,'比赛已经结束。',h.now()+1)
    if(action==='撤回')h.core.forget(row.id,'收回',{confirm:'forget',withdrawal:true})
    if(action==='原话撤回')h.store.update('memory_raw',{id:row.sourceRawId},{redacted:1})
    assert.equal(turn.valid(),false,action)
    assert.equal(window.valid(),false,action)
    assert.equal(service.historyWindowState().hourlyUsed,2)
  }
})
