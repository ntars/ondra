import assert from 'node:assert/strict'
import {test} from 'node:test'
import {pipeline, candidate} from './support/memory_pipeline.mjs'
import {observeNetwork} from './support/memory_network.mjs'
import {apply as graph} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-graph/lib/index.js'
import {apply as pool} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-pool/lib/index.js'
import {RecallRepository} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/service.js'
import {completeConfig} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-recall/lib/settings.js'
import {Injection} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/service.js'
import {completeConfig as injectConfig} from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-prompt-inject/lib/settings.js'

const caller = {personaId:'alice',sessionId:'room'}
const setup = ({ctx})=>{graph(ctx,{}); pool(ctx,{})}
const log = {warn(){}, error(message){throw Error(message)}}
const recallOf = (h,options={})=>new RecallRepository(h.core,h.ctx.get('ondra-memory-graph'),undefined,undefined,
  completeConfig(options),log,h.now)
const texts = answer=>answer.items.map(item=>item.text)
const lin = [Symbol(),'小林']
const contest = '摄影比赛最后什么结果？'
const fight = '摄影比赛时我和小林吵架，后来怎么样了？'
const story = '从头讲讲我和小林的相处经过'
const history = {intent:'history'}
const recent = {intent:'recent'}
const lines = [
  ['我报名了摄影比赛。','N1','open',{focus:'摄影比赛'}],
  ['摄影比赛时我和小林吵架了。','N2','open',{peer:lin,change:true,focus:'吵架',context:'摄影比赛'}],
  ['摄影比赛拿了银奖。','N1','result',{}],
  ['赛后我和小林互相道歉，和好了。','N2','result',{peer:lin,change:true}],
  ['我因为借钱又和小林闹翻了。','N3','open',{peer:lin,change:true,focus:'闹翻',cause:'借钱'}],
  ['我决定不再和小林来往。','N3','result',{peer:lin,change:true}],
]

// 真实入库、判重、分池、归组和重启。模型输出及人物、语义角色由样本提供。
function recording(t,batches) {
  return pipeline(t,{setup,batchSize:batches[0].length,extractOptions:{maxFacts:32},complete:(_,n)=>({
    facts:batches[n-1].map(([text,ref,stage,,extra],i)=>candidate(extra?.text ?? text,text,i,
      {purpose:'episode',event:{ref,stage},...extra})),
  })})
}

async function addBatch(h,rows) {
  const before = h.store.count('memory_event_member')
  const rawIds = []
  for (const [line] of rows) rawIds.push((await h.say(line)).rawId)
  const facts = h.core.listFacts()
  const ids = rawIds.map(rawId=>facts.find(row=>row.sourceRawId===rawId)?.id)
  assert.ok(ids.every(Boolean),JSON.stringify({ids,warnings:h.warnings}))
  assert.equal(h.store.count('memory_event_member')-before,rows.length,JSON.stringify(h.warnings))
  const marks = rows.map((row,i)=>({id:ids[i],...row[3]}))
  return {ids,marks}
}

async function replay(t, rows=lines) {
  const h = recording(t,[rows])
  const data = await addBatch(h,rows)
  h.boot()
  return {h,recall:recallOf(h),...data}
}

function baseline(h, recall, query) {
  const sources = Object.fromEntries(['prospective','audit','core','humanlike','decay','pool']
    .map(name=>[name,()=>h.ctx.get('ondra-memory-'+name)]))
  const inject = new Injection({sources:{...sources,recall:()=>recall},log,now:h.now,settings:injectConfig({})})
  return inject.render({query,at:h.now(),only:['recall'],eventTurn:true}).text
}

test('同一份争吵经历兼作比赛插曲和争执开端，两件事各有结果，关系回顾跨事件但去重',async t=>{
  const {h,recall,ids,marks} = await replay(t)
  assert.match(baseline(h,recall,story),/多件事都可能，指代未定/)
  const saved = h.core.listFacts()
  const links = h.store.select('memory_link')
  const members = h.store.select('memory_event_member')
  const read = observeNetwork(recall,caller,[...marks,{id:ids[1],alsoIn:ids[0],stage:'milestone'}])
  const competition = read('从头讲讲摄影比赛的经过')
  const dispute = read(fight)
  assert.deepEqual(texts(competition),[0,1,2].map(i=>lines[i][0]))
  assert.deepEqual(texts(dispute),[1,3].map(i=>lines[i][0]))
  assert.equal(competition.items[1].id,dispute.items[0].id)
  assert.equal(competition.items[1].stage,'milestone')
  assert.equal(dispute.items[0].stage,'open')
  assert.deepEqual(texts(read(contest)),[lines[0][0],lines[2][0]])
  assert.deepEqual(texts(read(story,history)),[1,3,4,5].map(i=>lines[i][0]))
  assert.equal(read(story,history).basis,'reported')
  assert.deepEqual(texts(read('上次我说小林怎么样了？',recent)),[lines[5][0]])
  assert.equal(read(story,{...history,asOf:h.now()}).status,'unknown')
  assert.equal(read('那后来呢？').status,'unknown')
  assert.equal(read('摄影比赛时我和小李吵架，后来怎么样了？').status,'unknown')
  assert.deepEqual(texts(read('比赛时和小林吵架后来呢？')),texts(dispute))
  assert.deepEqual(texts(read('和小林吵架之后怎么样？')),texts(dispute))
  assert.equal(h.requests.length,1)
  assert.deepEqual(h.core.listFacts(),saved)
  assert.deepEqual(h.store.select('memory_link'),links)
  assert.deepEqual(h.store.select('memory_event_member'),members)
})

test('对照组把两次争执并成同一事件时，现有提示带回了较晚的决定',async t=>{
  const rows = [lines[1],lines[3],[lines[4][0],'N2','reopen'],[lines[5][0],'N2','result']]
  const {h,recall} = await replay(t,rows)
  const prompt = baseline(h,recall,fight)
  assert.match(prompt,/不再和小林来往/)
  assert.doesNotMatch(prompt,/互相道歉/)
})

test('同场多人按一次动作核对出借人、接收人、物品和地点。人物共现不能算作与用户的关系',async t=>{
  const zhou = [Symbol(),'小周'], camera = [Symbol(),'相机'], shop = [Symbol(),'旧书店']
  const actions = [
    ['小林在旧书店把相机借给小周。','N4','open',{from:lin,to:zhou,object:camera,place:shop}],
    ['小周在车站把镜头借给小林。','N5','open',{from:zhou,to:lin,object:[Symbol(),'镜头'],place:[Symbol(),'车站']}],
  ]
  const {recall,marks} = await replay(t,[...lines,...actions])
  const read = observeNetwork(recall,caller,marks)
  const action = {intent:'action'}
  assert.deepEqual(read('旧书店的相机是谁借给谁的？',action).items.map(i=>i.roles),
    [{from:'小林',to:'小周',object:'相机',place:'旧书店'}])
  assert.deepEqual(read('镜头是小林借给小周的吗？',action).items.map(i=>i.roles),
    [{from:'小周',to:'小林',object:'镜头',place:'车站'}])
  assert.equal(read('旧书店的镜头是谁借的？',action).status,'unknown')
  assert.equal(read('相机是小李借给小周的吗？',action).status,'unknown')
  assert.equal(read('我和小周的关系怎么样？',history).status,'unknown')
  assert.deepEqual(texts(read(story,history)),[1,3,4,5].map(i=>lines[i][0]))
})

test('两位小林不自动合并。代词、未核实别名和伪造人名都不给出跨事件答案',async t=>{
  const other = [Symbol(),'小林']
  const rows = [...lines,['我和同事小林一起参加读书会。','N4','open',{peer:other}],
    ['我和他后来去露营了。','N5','open',{peer:[lin[0],'他']}]]
  const {recall,marks,ids} = await replay(t,rows)
  const read = observeNetwork(recall,caller,[...marks,{id:ids[1],peer:[Symbol(),'小杨']}])
  assert.deepEqual(read(story,history),{status:'ambiguous',items:[]})
  assert.equal(read('我和他的关系？',history).status,'unknown')
  assert.equal(read('我和林老师的关系？',history).status,'unknown')
  assert.equal(read('我和小杨的关系？',history).status,'unknown')
  assert.equal(read(contest).status,'found')
})

test('猜测和感受不会因反复加固升级为事实。时间、梦境和同主题不能代替明确原因',async t=>{
  const rows = [...lines,['我猜小林因为比赛在躲我。','N4','open',
    {kind:'guess',peer:lin,focus:'躲我',cause:'比赛',change:true}],
    ['想到小林我就有些难过。','N5','open',{kind:'feeling',peer:lin,change:true}]]
  const {h,recall,ids,marks} = await replay(t,rows)
  const read = observeNetwork(recall,caller,marks)
  const graph = h.ctx.get('ondra-memory-graph')
  for (let i=0;i<8;i++) graph.link({from:ids[1],to:ids[6],relation:'same_topic',at:h.now()})
  graph.link({from:ids[0],to:ids[5],relation:'surreal',at:h.now()})
  assert.ok(graph.edgeOf(ids[1],ids[6],'same_topic').weight > 0.9)
  assert.deepEqual(read(story,history).items.slice(-2).map(i=>i.kind),['guess','feeling'])
  assert.deepEqual(texts(read('我和小林上次怎样？',recent)),[lines[5][0]])
  const cause = {intent:'cause'}
  assert.equal(read('小林是因为比赛躲我吗？',cause).status,'unknown')
  assert.equal(read('我因为摄影比赛和小林闹翻了吗？',cause).status,'unknown')
  assert.deepEqual(texts(read('我因为借钱和小林闹翻了吗？',cause)),[lines[4][0]])
})

test('关系近况的根据失效后不恢复从前的和好，但当时的结局仍能查到',async t=>{
  for (const action of ['改口','撤回','封存','海马体','原话遮蔽','拆出']) {
    const {h,recall,marks,ids} = await replay(t)
    const read = observeNetwork(recall,caller,marks)
    const id = ids[5]
    assert.deepEqual(texts(read(story,recent)),[lines[5][0]])
    if (action === '改口') h.core.revise(id,'决定不再来往的是另一个人。')
    if (action === '撤回') h.core.forget(id,'撤回',{confirm:'forget'})
    if (action === '封存') h.core.seal(id)
    if (action === '海马体') h.ctx.get('ondra-memory-pool').reassign(id,'hippocampus','待核对')
    if (action === '原话遮蔽') h.store.update('memory_raw',{id:h.core.getFact(id).sourceRawId},{redacted:1})
    if (action === '拆出') recall.graph.events.detach(id)
    assert.equal(read(story,recent).status,'unknown',action)
    assert.doesNotMatch(JSON.stringify(read(story,history)),/不再|另一个人/,action)
    assert.deepEqual(texts(read(fight)),[lines[1][0],lines[3][0]],action)
  }
})

test('同一条记忆在两条路径上同时淡忘，隐去的人名不能当检索依据或跨组跳板',async t=>{
  const rows = [...lines]
  rows[1] = ['摄影比赛时我跟朋友吵架了。对方是小林。','N2','open',lines[1][3],
    {text:'摄影比赛时我跟朋友吵架了。',detail:'对方是小林。'}]
  const {h,recall,marks,ids} = await replay(t,rows)
  const read = observeNetwork(recall,caller,[...marks,{id:ids[1],alsoIn:ids[0],stage:'milestone'}])
  assert.match(texts(read(fight))[0],/小林/)
  const at = h.now()+10*86400000
  let score = 0.25
  h.core.scoreForFact = row=>({score:row.id === ids[1] ? score : 1})
  const middle = read('从头讲讲摄影比赛的经过',{at})
  assert.equal(middle.items[1].render,'H')
  assert.doesNotMatch(middle.items[1].text,/小林/)
  assert.equal(read(story,{...history,at}).items.some(i=>i.id === ids[1]),false)
  score = 0.1
  assert.equal(read('从头讲讲摄影比赛的经过',{at}).items.some(i=>i.id === ids[1]),false)
  assert.equal(read(story,{...history,at}).items.some(i=>i.id === ids[1]),false)
})

test('角色切换和会话切换不能借旧标注取回记忆，回到原角色才可重用',async t=>{
  const {h,recall,marks} = await replay(t)
  const read = observeNetwork(recall,caller,marks)
  assert.equal(read(story,{...history,caller:{...caller,sessionId:'other'}}).status,'unknown')
  assert.equal(observeNetwork(recall,{...caller,sessionId:'other'},marks)(story,history).status,'unknown')
  for (let i=1;i<=9;i++) {
    h.select('other'+i)
    assert.deepEqual(read(story,history),{status:'unknown',items:[]})
    assert.equal(observeNetwork(recall,{...caller,personaId:'other'+i},marks)(fight).status,'unknown')
  }
  h.select('alice')
  assert.equal(read(story,history).items.length,4)
})

test('先讲近况再补往事。按发生时间问和按讲述顺序问有不同答案，撤回近期根据不复活旧状态',t=>{
  const h = pipeline(t,{setup})
  const recall = recallOf(h)
  const day = 86400000
  const tell = (text,daysAgo,delay)=>{
    const at = h.now()-delay
    const raw = h.core.appendTurn({text,at,role:'user',turnId:'e'+delay,meta:{historyOwner:caller}})
    const fact = h.core.addFact({by:'model',subject:'user',category:'event',kind:'episode',scope:'private',
      text,at,rawId:raw.id,happenedAt:h.now()-daysAgo*day,evidence:[{source:'USER',rawId:raw.id,quote:text}]})
    recall.graph.events.assign([{id:fact.id,event:{ref:'N1',stage:'result',targets:[],line:0,offset:0}}],at)
    return {id:fact.id,peer:lin,change:true}
  }
  const newer = '上个月我和小林闹翻了。', older = '去年冬天我和小林和好了。'
  const first = tell(newer,30,3000), second = tell(older,365,2000)
  const read = observeNetwork(recall,caller,[second,first])
  const latest = {intent:'latest'}
  assert.deepEqual(texts(read(story,history)),[older,newer])
  assert.deepEqual(texts(read(story,{...history,asOf:h.now()-60*day})),[older])
  assert.deepEqual(texts(read(story,recent)),[older])
  assert.deepEqual(texts(read(story,latest)),[newer])
  const tie = tell('我和小林那段时间其实还有联络。',30,1000)
  assert.equal(observeNetwork(recall,caller,[first,second,tie])(story,latest).status,'unknown')
  h.core.seal(first.id)
  assert.equal(read(story,latest).status,'unknown')
  assert.deepEqual(texts(read(story,recent)),[older])
})

test('反复倾诉超过六条时保留不同事件的成对转折。相同主题不把两次争执并成一次',async t=>{
  const incidents = [
    ['因为小组作业，我和小林争执了。','我和小林分开负责不同的部分。'],
    ['我和小林为合租的电费发生争执。','我和小林核对了账单，误会解开了。'],
    ['旅行订票让我和小林再次争执。','我和小林决定各自出发。'],
    ['我和小林在婚礼座位上又起了争执。','我和小林重新排好席位，相互道了歉。'],
  ]
  const rows = incidents.flatMap(([opening,closing],i)=>[
    [opening,'N'+(i+1),'open',{peer:lin,focus:'争执',change:true}],
    [closing,'N'+(i+1),'result',{peer:lin,change:true}],
  ])
  const {recall,marks} = await replay(t,rows)
  const read = observeNetwork(recall,caller,[...marks].reverse())
  const recap = read(story,history)
  assert.equal(recap.omitted,2)
  assert.deepEqual(texts(recap),[...incidents[0],...incidents[2],...incidents[3]])
  assert.equal(read('我和小林争执后来怎么样了？').status,'ambiguous')
  assert.equal(read('我和小林最近的关系怎么样？',{intent:'latest'}).status,'unknown')
  assert.deepEqual(texts(read(story,recent)),[incidents[3][1]])
})

test('旧标注的两条归属一起接受复核。提交前拆出、更正或封存交叉点，都不能再沿旧路径走',async t=>{
  for (const action of ['拆出','更正','封存']) {
    const {h,recall,marks,ids} = await replay(t)
    const read = observeNetwork(recall,caller,[...marks,{id:ids[1],alsoIn:ids[0],stage:'milestone'}])
    const past = '从头讲讲摄影比赛的经过'
    assert.ok(read(past).items.some(item=>item.id === ids[1]))
    if (action === '拆出') recall.graph.events.detach(ids[1])
    if (action === '更正') h.core.revise(ids[1],'我认错人了，吵架的是小周。')
    if (action === '封存') h.core.seal(ids[1])
    assert.deepEqual(texts(read(past)),[lines[0][0],lines[2][0]])
    assert.equal(read(fight).status,'unknown')
    assert.equal(read('摄影比赛时吵架后来怎么样了？').status,'unknown')
    assert.equal(read(story,history).items.some(i=>i.id === ids[1]),false)
  }
})

// 第二个合成故事。角色共享相同的提问、人物名、房租风波和会话名，成绩和争执结局各异。
function theater(prize='最佳原创奖',outcome='把话说开了') {
  const peer = [Symbol(),'小夏']
  return [
    ['我报名参加了校园短剧展演。','N1','open',{focus:'短剧展演'}],
    ['短剧展演排练时我和小夏发生了争执。','N2','open',{focus:'争执',context:'短剧展演',peer,change:true}],
    ['短剧展演拿了'+prize+'。','N1','result',{}],
    ['演出结束后我和小夏'+outcome+'。','N2','result',{peer,change:true}],
    ['后来我因为房租又和小夏吵架了。','N3','open',{focus:'吵架',cause:'房租',peer,change:true}],
    ['我决定以后不和小夏合租了。','N3','result',{peer,change:true}],
  ]
}

const questions = [
 ['短剧展演最后什么结果？','event',[0,2]],
 ['从头讲讲短剧展演的经过。','event',[0,1,2]],
 ['短剧展演时我和小夏的争执后来怎么样了？','event',[1,3]],
 ['小夏跟我那次争执，最后怎么了？','event',[1,3]],
 ['排练时和小夏发生争执，后来怎么样了？','event',[1,3]],
 ['短剧展演拿的什么奖？','event',[0,2]],
 ['学校演戏那回得奖没？','event',[0,2]],
 ['和小夏排练闹别扭，最后和好了吗？','event',[1,3]],
 ['我和小夏为了房租吵架，后来呢？','event',[4,5]],
 ['后来房租那件事有下文吗？','event',[4,5]],
 ['我和小夏怎么一步步变成这样的？','history',[1,3,4,5]],
 ['最后一次和你说小夏，我提到什么？','recent',[5]],
 ['我跟小夏是因为房租吵架的吗？','cause',[4]],
 ['小夏跟我吵架的原因是什么？','cause',[4]],
 ['短剧展演时我和小周争执，后来怎么样？','event',[]],
 ['合唱比赛时我跟小夏争执，后来呢？','event',[]],
 ['我和小夏是不是因为短剧展演吵架？','cause',[]],
 ['我跟小夏的弟弟相处得如何？','history',[]],
 ['我和小夏的室友后来怎么样了？','recent',[]],
 ['我和小夏雨的相处经过呢？','history',[]],
 ['那个人后来怎么样了？','event',[]],
 ['我和他因为房租吵架了吗？','cause',[]],
 ['你还记得小夏和小周平时如何相处吗？','history',[]],
 ['小夏的联系方式是什么？','event',[]]
]

test('短剧与合租的 24 个问法，不能取错人或事件，单独记录漏取',async t=>{
  const {recall,ids,marks} = await replay(t,theater())
  const read = observeNetwork(recall,caller,[...marks,{id:ids[1],alsoIn:ids[0],stage:'milestone'}])
  const misses = []
  for (const [q,intent,targets] of questions) {
    const actual = read(q,{intent}).items.map(i=>i.id)
    if (!actual.length && targets.length) misses.push(q)
    else assert.deepEqual(actual,targets.map(i=>ids[i]),q)
  }
  // 当前有依据的 14 问能找全 12 问。只把完整证据算作命中，不能用错取来换覆盖率。
  t.diagnostic('漏取 '+misses.length+' 问 '+JSON.stringify(misses))
  assert.ok(misses.length <= 2,'漏取增加 '+JSON.stringify(misses))
})

test('五个角色各有同名人物和不同结局，切回旧角色可用，其他四个角色的旧引用不能取材',async t=>{
  const personas = ['alice','bob','chloe','diego','eva']
  const awards = ['最佳原创奖','舞台美术奖','最佳表演奖','观众选择奖','最佳导演奖']
  const endings = ['把话说开了','各自离开了','说好下周再聊','向彼此道了歉','约好当面聊聊']
  const batches = awards.map((prize,i)=>theater(prize,endings[i]))
  const h = recording(t,batches)
  const readers = []
  for (const [i,personaId] of personas.entries()) {
    h.select(personaId)
    const {ids,marks} = await addBatch(h,batches[i])
    marks.push({id:ids[1],alsoIn:ids[0],stage:'milestone'})
    const read = observeNetwork(recallOf(h),{...caller,personaId},marks)
    readers.push({ids,read})
  }
  for (const i of [4,2,3,0,1,3,2,4,1,0]) {
    h.select(personas[i])
    for (const [j,{read,ids}] of readers.entries()) {
      for (const [q,intent,targets] of [questions[0],questions[2],questions[10],questions[11]]) {
        const answer = read(q,{intent})
        const visible = i === j ? targets : []
        assert.deepEqual(answer.items.map(s=>s.id),visible.map(k=>ids[k]))
        assert.deepEqual(texts(answer),visible.map(k=>batches[i][k][0]))
      }
    }
  }
  assert.equal(h.requests.length,5)
  assert.equal(h.store.count('memory_fact'),30)
})

test('仅验证人工提供查找词时原有补查能找到的范围，保留跨事件歧义',async t=>{
  const {h} = await replay(t,theater())
  const service = recallOf(h,{assistedRecall:'search'})
  const expand = term=>service.openRecallTurn(caller,()=>true).read({scope:'expand',terms:[term]})
  const rehearsal = expand('排练')
  assert.match(rehearsal.text,/争执[\s\S]*把话说开了/)
  assert.doesNotMatch(rehearsal.text,/房租|原创奖/)
  const show = expand('展演')
  assert.match(show.text,/最佳原创奖/)
  assert.match(show.text,/指代未定/)
  assert.equal(h.requests.length,1)
})
