import assert from 'node:assert/strict'
import { readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { test } from 'node:test'
import { pipeline, candidate } from './support/memory_pipeline.mjs'
import { createExternalBranch } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-magpie/lib/external.js'

for (const direct of [true, false]) {
  test((direct ? '直接写入' : '经过判重') + '按原角色、会话和逐条原文归档，切换角色不会接走在途结果', async t => {
    const first = '我每年生日都去白榆湾看海'
    const next = '今年想坐船过去'
    const foreign = '我最近在学小提琴'
    const other = '另一个窗口有一盆绿萝'
    const pause = Promise.withResolvers()
    const h = pipeline(t, { direct, async complete() {
      await pause.promise
      return {facts:[candidate('用户过生日会在白榆湾看海', first), candidate('用户今年打算坐船', next, 2)]}
    } })
    const original = await h.say(first, '坐船吗')
    h.boot()
    h.select('bob')
    await h.say(foreign)
    h.select('alice')
    await h.say(other, '', 'another-room')
    assert.equal(h.requests.length, 0)
    const live = h.say(next)
    assert.equal(h.requests.length, 1)
    h.select('bob')
    pause.resolve()
    const last = await live
    assert.equal(last.facts, 2, h.warnings.join('\n'))
    const body = h.requests[0].messages[0].content
    assert.ok(body.includes(first) && body.includes(next) && !body.includes(foreign) && !body.includes(other))
    assert.equal(h.core.countFacts(), 0)
    h.select('alice')
    const rows = h.core.listFacts()
    assert.equal(rows.find(row => row.text.includes('白榆湾')).sourceRawId, original.rawId)
    assert.equal(rows.find(row => row.text.includes('坐船')).sourceRawId, last.rawId)
    assert.equal(h.core.projectHistoryFacts(rows, {personaId:'alice',sessionId:'room'}).length, 2)
    assert.equal(h.core.projectHistoryFacts(rows, {personaId:'alice',sessionId:'another-room'}).length, 0)
  })
}

test('逐字校验以真正展示过的发言为准，防冒充用户，允许有出处的角色朋友', async t => {
  const friend = '我的朋友小禾今天搬家了'
  const guess = '你昨天腰疼了一整天'
  const repeated = '这是两次完全一样的话'
  const omitted = '这句被输入窗口裁掉'
  const h = pipeline(t, {extractOptions:{maxInputChars:500}, complete:() => ({facts:[
    candidate('小禾今天搬了家',friend,1,{subject:'小禾'}),
    candidate('用户昨天腰疼了一天',guess,1),
    candidate('小满今天搬家了',friend,1,{subject:'小满'}),
    candidate('无歧义时可自动找回序号', '用户自己明确说过', 87),
    candidate('不能随便猜位置',repeated,99),
    candidate('不能凭没看过的内容入库',omitted,0),
  ]})})
  const messages = [
    {role:'user',text:omitted + '甲'.repeat(500)},
    {role:'assistant',text:friend + '。' + guess + '。'},
    {role:'user',text:repeated}, {role:'user',text:repeated},
    {role:'user',text:'这句话是用户自己明确说过的',rawId:'fixture-id'},
  ]
  const result = await h.extract.propose({turnId:'one',messages})
  assert.ok(!h.requests[0].messages[0].content.includes(omitted))
  assert.deepEqual(result.facts.map(f => f.subject), ['小禾','user'])
  assert.equal(result.facts[0].evidence[0].source, 'SELF')
  assert.equal(result.facts[1].evidence[0].rawId, 'fixture-id')
  assert.equal(result.rejections.length, 4)
})

test('上游失败、截断、重启后仍按原会话继续，成功后不重复提炼', async t => {
  const text = '上周把白榆湾拍进了毕业短片'
  const h = pipeline(t, {complete:(_, n) => {
    if (n === 1) throw new Error('offline')
    // JSON 里的引文包含旧格式标记。截断时不能把其中一行当完整结果结算。
    if (n === 2) return '{"facts":[{"text":"用户拍过短片","evidence":[{"quote":"[USER]「白榆湾」'
    return {facts:[candidate('用户的毕业短片拍了白榆湾',text)]}
  }})
  const source = await h.say(text)
  assert.equal((await h.say('还有一句')).reason, 'extract-failed')
  h.boot()
  assert.equal((await h.say('继续聊上次')).reason, 'extract-failed')
  assert.equal(h.core.countFacts(),0)
  h.boot()
  assert.equal((await h.say('继续', '', 'new')).reason, 'batched')
  assert.equal(h.requests.length, 2)
  assert.equal((await h.say('回来了', '', 'room', 1200000)).facts, 1, h.warnings.join('\n'))
  assert.equal(h.core.listFacts()[0].sourceRawId, source.rawId)
  assert.equal(h.requests.length, 3)
})

test('围栏内的半截 JSON 不作为行式数据结算，原有完整的行式和键值引文仍能核验', async t => {
  const text = '我上周搬去了绍兴'
  const outputs = [
    '```json\n[{"text":"搬家","evidence":[{"quote":"[USER]「我上周搬去了绍兴」',
    '- [place] 用户上周搬去了绍兴 | [USER]「我上周搬去了绍兴」',
    'text: 用户上周搬去了绍兴\ncategory: place\nquote: 我上周搬去了绍兴',
  ]
  const h = pipeline(t,{complete:(_,n)=>outputs[n-1]})
  for (const path of ['none','line','key-value']) {
    const result = await h.extract.propose({turnId:path,messages:[{role:'user',text}]})
    assert.equal(result.parsePath,path)
    assert.equal(result.ok,path!=='none')
    assert.equal(result.facts.length,path==='none'?0:1)
    if (result.ok) assert.equal(result.facts[0].evidence[0].quote,text)
  }
})

test('正常结束但谈心尾部缺括号，仅取独立完整且有原话的事实，不结算谈心或吞掉未核实的承诺', async t => {
  const text = '我去青禾面试了，有点紧张'
  const facts = [candidate('用户面试了', '我去青禾面试了'),candidate('用户已被录用','已经录用了')]
  const heartTalks = [[{messageIndex:0,quote:'我去青禾面试了'},{messageIndex:0,quote:'有点紧张'}]]
  const missing = body => JSON.stringify(body).slice(0,-2)+'}'
  const body = missing({facts,heartTalks})
  const outputs = [
    {text:body,finishKind:'stop'},
    {text:body,finishKind:'length'},
    {text:body.slice(0,-1),finishKind:'stop'},
    {text:missing({heartTalks,facts}),finishKind:'stop'},
    {text:missing({facts,promises:[{action:'kept'}],heartTalks}),finishKind:'stop'},
    {text:JSON.stringify({facts,heartTalks}),finishKind:'stop'},
  ]
  const h = pipeline(t,{complete:(_,n)=>outputs[n-1]})
  const read = () => h.extract.propose({turnId:'one',messages:[{role:'user',text}],includeHeartTalks:true})
  const safe = await read()
  assert.deepEqual(safe.facts.map(f=>f.text),['用户面试了'])
  assert.deepEqual(safe.heartTalks,[])
  assert.equal(safe.rejections[0].code,'quote-not-verbatim')
  for (const reason of ['truncated','invalid-output','invalid-output','invalid-output']) {
    const failed = await read()
    assert.equal(failed.reason, reason)
    assert.equal(failed.facts.length,0)
  }
  assert.deepEqual((await read()).heartTalks,[{first:0,last:0}])
})

test('过长的批次在原预算内保住短句和长句首尾，不能引用未展示的长句中段', async t => {
  const start = '我在宁波参加毕业展'
  const hidden = '不该凭空引用的中段原话'
  const end = '最后选了白榆湾的照片'
  const long = '拍照的时候' + '🥝🌤'.repeat(120) + hidden + '🍂🌧'.repeat(120) + end
  const h = pipeline(t, {batchSize:2,extractOptions:{maxInputChars:500},complete:() => ({facts:[
    candidate('用户参加了宁波的毕业展',start),
    candidate('用户在海边选好了照片',end,2),
    candidate('用户说过未展示的原话',hidden,2),
  ]})})
  await h.say(start,'选哪一张呢')
  const result = await h.say(long,'好长的回复'.repeat(100))
  const shown = h.requests[0].messages[0].content
  assert.ok(shown.length <= 500 && shown.includes(start) && shown.includes(end))
  assert.ok(!shown.includes(hidden) && !shown.includes('\ufffd') && shown.isWellFormed())
  assert.equal(h.requests.length,1)
  assert.equal(result.facts,2,h.warnings.join('\n'))
  const saved = h.core.listFacts().find(f => f.text.includes('照片'))
  assert.equal(h.core.getRaw(saved.sourceRawId).text,long)
})

test('确认耗尽输出时整批保留，重启后分两段按原触发处理，已成形的前半份也不提前落库', async t => {
  const turns = ['海边拍照', '白榆湾投稿', '作品入围', '收到奖杯', '展览闭幕']
  const h = pipeline(t, {batchSize:5, complete:({messages},n) => {
    if (n===1) return {finishKind:'max-tokens',text:JSON.stringify({facts:[candidate('错误的半份',turns[0])]})}
    const current = messages[0].content.split('\n').filter(s=>/^\[\d+\] USER:/.test(s))
    return {facts:current.map(line=>{
      const [,index,quote]=line.match(/^\[(\d+)\] USER: (.+)$/)
      return candidate(quote,quote,Number(index))
    })}
  }})
  for (const line of turns) await h.say(line,'我在听')
  assert.equal(h.core.countFacts(),0)
  assert.equal(h.requests.length,1)
  h.boot()
  h.select('bob')
  await h.say('另一位角色',undefined,'other')
  assert.equal(h.requests.length,1)
  h.select('alice')
  const left = await h.say('新的话题')
  assert.equal(left.turns,3)
  assert.equal(left.facts,3,h.warnings.join('\n'))
  assert.equal(h.requests.length,2)
  assert.doesNotMatch(h.requests.at(-1).messages[0].content,/收到奖杯|另一位角色|新的话题/)
  h.boot()
  assert.equal((await h.say('还在这里')).reason,'batched')
  const right = await h.say('继续说')
  assert.equal(right.turns,2)
  assert.equal(h.requests.length,3)
  const saved=h.core.listFacts()
  assert.deepEqual(saved.map(f=>f.text).sort(),[...turns].sort())
  for (const row of saved) assert.equal(h.core.getRaw(row.sourceRawId).text,row.text)
})

test('外部网关和流式响应均能识别推理耗尽与半份结果，重启后按原触发分段，不提高限额',async t=>{
  for(const stream of [false,true]){
    const calls=[]
    const lines=['我去面试了','人事发了录用通知','我交回了材料','今天正式入职']
    const adapter=createExternalBranch({settings:{externalBaseUrl:'https://fixture.invalid'},fetchImpl:async()=>{
      const step=calls.length
      const content=step===1 ? (stream?JSON.stringify({facts:[candidate('半份不能写入',lines[0])]}):'')
        : JSON.stringify({facts:lines.slice(2*step-4,2*step-2).map((text,i)=>candidate(text,text,i))})
      const finish_reason=step===1?'length':'stop'
      const message={content,reasoning_content:'推理内容不得入库'}
      if(!stream) return Response.json({choices:[{message,finish_reason}]})
      const chunks=[{choices:[{delta:message}]},{choices:[{delta:{},finish_reason}]},{choices:[],usage:{}}]
      return new Response(chunks.map(x=>'data: '+JSON.stringify(x)+'\n\n').join('')+'data: [DONE]\n\n',
        {headers:{'content-type':'text/event-stream; charset=utf-8'}})
    }})
    const h=pipeline(t,{batchSize:4,extractOptions:{maxTokens:960},complete:async q=>{
      calls.push(q)
      const result=await adapter.complete(q)
      return {...result,finishKind:result.finishKind ?? 'stop'}
    }})
    for (const text of lines) await h.say(text)
    assert.equal(h.extract.stats().lastError,'truncated')
    assert.equal(calls.length,1)
    assert.equal(h.core.countFacts(),0)
    h.boot()
    assert.equal((await h.say('新消息')).turns,2)
    h.boot()
    assert.equal((await h.say('继续')).turns,2)
    assert.deepEqual(calls.map(q=>q.maxTokens),[960,960,960])
    assert.deepEqual(calls.map(q=>q.system.includes('分段重试')),[false,true,true])
    assert.deepEqual(h.core.listFacts().map(row=>row.text).sort(),[...lines].sort())
  }
})

test('持续失败也不会每轮付费重试，连续故障后先处理完整的新一批', async t => {
  const h = pipeline(t, {batchSize:4,complete:(_,i) => i <= 2 ? '{"facts":[' : {facts:[]}})
  for (let i = 1; i <= 9; i++) {
    await h.say('第' + i + '次交流')
    if (i === 5) h.boot()
    if (i === 8) assert.equal(h.requests.length,2)
  }
  assert.equal(h.requests.length,3)
  assert.match(h.requests[2].messages[0].content,/第6次交流/)
  assert.doesNotMatch(h.requests[2].messages[0].content,/第1次交流/)
  await h.say('继续聊')
  assert.match(h.requests[3].messages[0].content,/第1次交流/)
})

test('提炼期间撤回原话时，其他消息各自按证据判断', async t => {
  const secret = '我曾在白榆湾租过一间房'
  const open = '我准备下周开始学小提琴'
  const pause = Promise.withResolvers()
  const h = pipeline(t, {async complete() {
    await pause.promise
    return {facts:[candidate('用户在白榆湾有租房经历',secret),candidate('用户准备学习小提琴',open,1)]}
  }})
  const raw = await h.say(secret)
  const fact = h.core.addFact({text:secret,rawId:raw.rawId})
  const live = h.say(open)
  h.core.forget(fact.id, '测试', {confirm:'forget'})
  pause.resolve()
  assert.equal((await live).facts, 1)
  assert.deepEqual(h.core.listFacts({state:'active'}).map(f => f.text), ['用户准备学习小提琴'])
})

test('单条写库失败重启后只在原会话补写，保留原出处，正常项和谈心不重放，也不追加调用', async t => {
  for (const direct of [false,true]) {
    let talks = 0
    const first = '我在青藤书店挑了一本画册'
    const second = '我想把它送给刚搬家的朋友'
    const h = pipeline(t,{direct,setup({ctx}) {
      ctx.provide('ondra-relationship',{acceptsHeartTalks:true, recordHeartTalk(){talks++}})
    },complete:(_,n) => n===1 ? {
      facts:[candidate('用户在青藤书店买了画册。',first,0,{purpose:'episode',cues:['美术书']}),
        candidate('用户打算给朋友准备乔迁礼物。',second,1,{purpose:'episode'}),
        candidate('错误引文不能进入补写队列','没有这样的原话')],
      heartTalks:[[{messageIndex:0,quote:first},{messageIndex:1,quote:second}]],
    } : {facts:[]}})
    const send = (text,n) => h.intake.ingest({turnId:'book-'+n,at:h.now(),lines:[{role:'user',text}],
      exchange:{personaId:'alice',sessionId:'room',messageId:'book-'+n}},5000)
    const start = await send(first,0)
    h.db.exec("CREATE TEMP TRIGGER block_book BEFORE INSERT ON memory_fact WHEN instr(NEW.text,'青藤书店')>0 BEGIN SELECT RAISE(FAIL,'test write failure'); END")
    assert.equal((await send(second,1)).facts,1)
    assert.equal(talks,1)
    const file = join(h.root,'extract-queue.json')
    const interrupted = readFileSync(file,'utf8')
    assert.equal(JSON.parse(interrupted).writes.length,1)
    assert.doesNotMatch(interrupted,/乔迁礼物|错误引文/)
    h.boot()
    await h.say('同一会话依然写不进去')
    h.db.exec('DROP TRIGGER block_book')
    h.boot()
    h.select('bob')
    await h.say('换角色的第一句话')
    assert.equal(h.core.countFacts(),0)
    h.select('alice')
    await h.say('同角色的另一段会话',undefined,'other')
    assert.equal(h.core.countFacts(),1)
    assert.equal(h.requests.length,1)
    await h.say('现在重新聊一件事')
    assert.equal(h.requests.length,2)
    assert.doesNotMatch(h.requests[1].messages[0].content.split('以下是旧资料')[0],/青藤|搬家/)
    const book = h.core.listFacts().find(row=>row.sourceRawId===start.rawId)
    assert.deepEqual(h.core.structureOf(book).cues,['美术书'])
    assert.equal(book.createdAt,h.core.getRaw(start.rawId).createdAt)
    assert.equal(h.core.countFacts(),2)
    assert.equal(JSON.parse(readFileSync(file,'utf8')).writes,undefined)
    // 模拟提交成功、清理队列前断电。
    writeFileSync(file,interrupted)
    h.boot()
    await h.say('重启后继续')
    assert.equal(h.core.countFacts(),2)
    assert.equal(h.core.getFact(book.id).timesSaid,0)
    assert.equal(h.requests.length,2)
    assert.equal(talks,1)
  }
})

test('补写前重新核对来源和更正目标，不能复活撤回原话或覆盖期间的手动编辑', async t => {
  for (const stop of ['允许更正','手动编辑','撤回来源']) {
    const old = '我住在宁波海曙区'
    const update = '上次说错了，我住在宁波江北区'
    const h = pipeline(t,{batchSize:1,complete:(_,n) => ({facts:n>2 ? [] : [
      candidate(n===1?'用户住在宁波海曙区':'用户住在宁波江北区',n===1?old:update,0,
        {kind:'fact',category:'place',...(n===2?{related:{ref:'R1',mode:'correct'}}:{})}),
    ]})})
    await h.say(old)
    const original = h.core.listFacts()[0]
    h.db.exec("CREATE TEMP TRIGGER block_change BEFORE UPDATE OF text ON memory_fact BEGIN SELECT RAISE(FAIL,'test revise failure'); END")
    const failed = await h.say(update)
    h.db.exec('DROP TRIGGER block_change')
    assert.equal(h.core.getFact(original.id).revisions,0)
    if (stop==='手动编辑') h.core.revise(original.id,'由用户自己确认的地址')
    if (stop==='撤回来源') {
      const source = h.core.addFact({text:update,rawId:failed.rawId})
      h.core.forget(source.id,'撤回',{confirm:'forget',withdrawal:true})
    }
    h.boot()
    await h.say('明天想去散步')
    const rows = h.core.listFacts({state:'active'})
    assert.equal(rows.length,1)
    assert.equal(rows[0].text,stop==='手动编辑'?'由用户自己确认的地址':stop==='允许更正'?'用户住在宁波江北区':original.text)
    assert.equal(h.core.factAt(original.id,original.createdAt).text,original.text)
    assert.equal(h.requests.length,3)
  }
})
