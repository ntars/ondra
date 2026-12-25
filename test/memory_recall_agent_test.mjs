// DSH + Cordis + SQLite + Magpie + pi-ai，使用独立 profile 和全新会话目录。
import fs from 'node:fs'
import path from 'node:path'
import {pathToFileURL} from 'node:url'
import assert from 'node:assert/strict'

import os from 'node:os'
import net from 'node:net'
net.Socket.prototype.connect=()=>{throw new Error('此用例禁止联网')}
const dsh=process.argv[2] ?? process.env.ONDRA_TEST_DSH_ROOT
const source=process.argv[3] ?? process.env.ONDRA_TEST_PROFILE ?? path.resolve(import.meta.dirname,'../plugin-profile')
if (!dsh) {
  console.log('SKIP memory chat integration · node test/memory_recall_agent_test.mjs <dsh> [profile]')
  process.exit(0)
}
const temp=path.resolve(os.tmpdir())
const home=fs.mkdtempSync(path.join(temp,'ondra-recall-agent-'))
// 发行包将 SDK 和 profile 分开放置。只在临时目录接上 SDK，不改用户目录或装配产物。
const profile=path.join(home,'profile')
const sdkLink=path.join(profile,'node_modules/@deepseek-ai')
process.once('exit',()=>{
  if(path.dirname(home)!==temp || !path.basename(home).startsWith('ondra-recall-agent-'))return
  try{
    if(fs.lstatSync(sdkLink,{throwIfNoEntry:false})?.isSymbolicLink())fs.unlinkSync(sdkLink)
    fs.rmSync(home,{recursive:true,force:true,maxRetries:3})
  }catch(error){console.error('Isolated test directory retained:',home,error.code)}
})
fs.cpSync(path.join(source,'node_modules/@ondra'),path.join(profile,'node_modules/@ondra'),{recursive:true})
fs.symlinkSync(path.resolve(dsh,'node_modules/@deepseek-ai'),sdkLink,process.platform==='win32'?'junction':'dir')
Object.assign(process.env,{HOME:home,USERPROFILE:home,DSH_HOME:path.join(home,'dsh'),ONDRA_HOME:path.join(home,'ondra'),ONDRA_DESKTOP_IN_PROCESS:'1',ONDRA_MOCK_ONLY:'fictional'})
const load=name=>import(pathToFileURL(name))
const sdk=name=>load(path.join(dsh,'node_modules/@deepseek-ai',name,'lib/index.js'))
const plugin=(name,entry='index')=>load(path.join(profile,'node_modules/@ondra','cordis-plugin-ondra-'+name,'lib',entry+'.js'))
const host='api.deepseek.com.mock.invalid'

const {Context}=await sdk('cordis')
const {HarnessSdkJsonRpcServer}=await sdk('dsh-sdk-jsonrpc-server')

const has=(x,s)=>JSON.stringify(x).includes(s)

async function fixture(variant,mode,run,{high=true,direct=false}={}) {
  let subject='fixture-A'
  const sessionId='ondra-offline-A'
  const dir=path.join(home,variant)
  fs.mkdirSync(dir)
  const ctx=new Context()
  const configs={
    'dsh-session-persistence-jsonl':{root:path.join(dir,'sessions'),compression:'none'},
    'dsh-system-prompt':{includeHarnessIdentity:false,includeRuntimeContext:false},
    'dsh-llm-pi-ai':{providers:{'magpie-user-api':{displayName:'自定义模型 API',api:'openai-completions',baseURL:'https://'+host+'/v1',apiKeyEnv:'ONDRA_MOCK_ONLY',defaultContextWindow:32768,defaultMaxTokens:4096,models:[{id:'deepseek-flash'}]}}}
  }
  if(high) configs['dsh-llm-pi-ai'].providers['magpie-user-api'].models[0].reasoningEfforts={high:'high'}
  for(const name of ['dsh-session-projection','dsh-session-persistence-jsonl','dsh-session','dsh-llm','dsh-system-prompt','dsh-tools','dsh-tool-executor-native','dsh-agent','dsh-agent-loop','dsh-token-meter','dsh-llm-pi-ai']) {
    const entry=await sdk(name)
    await ctx.plugin(entry.default??entry,configs[name]??{})
  }
  ctx.provide('ondra-persona-loader',{active:()=>({id:subject}),activeId:()=>subject})
  const use=async (name,config={})=>ctx.plugin(await plugin(name),config)
  await use('config-schema')
  await use('store-sqlite',{path:path.join(dir,'facts.db')})
  await use('memory-core')
  await use('magpie',{maxAttempts:1})
  await ctx.plugin(await plugin('magpie','user-api'),{model:'deepseek-flash'})
  for(const name of ['memory-graph','memory-pool','memory-dedupe','memory-audit','memory-recall','prompt-inject','inject-dedupe','organ-gate','relationship','filter-chain']) {
    await use(name,name==='memory-recall'?(mode==='legacy'?{historyWindow:true}:{'assisted-recall':mode}):name==='filter-chain'?{reviewEnabled:false}:{})
  }
  await use('dialogue')
  const memory=ctx.get('ondra-memory-core')
  const history=ctx.get('ondra-memory-recall')
  assert.equal(memory.ownerKey,subject)
  const make=(key,text,utterance,session,ago)=>{
    const at=Date.now()-ago
    const raw=memory.appendTurn({turnId:key,role:'user',text:utterance,at,meta:{historyOwner:{sessionId:session,personaId:subject}}})
    return memory.addFact({kind:'episode',text,at,subject:'user',category:'event',scope:'private',rawId:raw.id,evidence:[{source:'USER',quote:utterance,rawId:raw.id}]})
  }

  const events=[]
  const errors=[]
  ctx.on('agent/error',({error})=>errors.push(String(error)))
  const server=new HarnessSdkJsonRpcServer(ctx,{
    notify(method,data){if(method==='session.event')events.push(data.event)},
    request(){throw Error('Unexpected request')}
  })

  const send=async text=>{
    const earlier=events.length
    await server.handleRequest('session/prompt',{sessionId,contentBlocks:[{type:'text',text}]})
    await server.handleRequest('session/wait',{sessionId})
    const part=events.slice(earlier)
    return {reason:part.findLast(e=>e.type==='turn/end')?.data.reason,part,
      text:part.filter(e=>e.type==='assistant/message').flatMap(e=>e.data.message.content.filter(block=>block.type==='text').map(b=>b.text)).join('')}
  }
  try{
    await server.handleRequest('initialize',{cwd:dir,provider:direct?'magpie-user-api':'magpie',model:direct?'deepseek-flash':'group/ntars',...(high?{reasoningEffort:'high'}:{})})
    assert.equal(history.settings.assistedRecall,mode==='legacy'?'off':mode==='verify'?'search':mode)
    await run({ctx,history,memory,make,send,sessionId,errors,select:id=>{subject=id}})
  }finally{
    await server.handleRequest('shutdown',{})
    await ctx.fiber.dispose()
  }
  return dir
}

const summary='用户用陶笛录过秋日信号。'
const original='我拿陶笛录了秋日信号，还喝了香草茶。'
const hidden='隔壁会话里的黑檀木唱片'
const search={scope:'search',terms:['陶笛','录音']}
const quote={scope:'quote',ref:'M1'}
const preamble='让我查查以前的记录。'
const marker='fixture-thinking'
const final='想起来了。'
const wire=[]
let plan
function mock(...steps) {
  wire.length=0
  plan=steps
}
globalThis.fetch=async (input,init)=>{
  const req=new Request(input,init)
  assert.equal(new URL(req.url).hostname,host)
  const body=await req.json()
  wire.push(body)
  assert.ok(plan.length,'出现计划外的请求')
  const step=plan.shift()
  const response=typeof step==='function'?step():step
  const sse=(delta,finish_reason=null)=>'data: '+JSON.stringify({id:'synth-'+wire.length,
    object:'chat.completion.chunk',created:1,model:'deepseek-flash',choices:[{index:0,delta,finish_reason}],
    ...(finish_reason?{usage:{prompt_tokens:100,completion_tokens:10,total_tokens:110}}:{})})+'\n\n'
  const calls=typeof response==='string'?[]:[response].flat().map((args,index)=>({
    index,id:'call_'+wire.length+'_'+index,type:'function',
    function:{name:args.tool??'read_history',arguments:JSON.stringify(args.input??args)}
  }))
  const out=sse({role:'assistant',reasoning_content:marker})+sse({content:calls.length?preamble:response})+
    (calls.length?sse({tool_calls:calls}):'')+sse({},response?.truncated?'length':calls.length?'tool_calls':'stop')
  return new Response(out+'data: [DONE]\n\n',{headers:{'Content-Type':'text/event-stream'}})
}

function initial({make,sessionId}) {
  make('other',hidden,hidden,'other',4000)
  return make('record',summary,original,sessionId,400000)
}
const toolsOf=body=>body.tools?.map(e=>e.function.name)??[]
const contentOf=body=>body.messages.filter(m=>m.role==='tool').map(m=>m.content).join()
const question='那次发生了什么来着？'
for(const variant of ['desktop','desktop-high','direct-high','withdrawn-before-high']){
  const dir=await fixture(variant,'verify',async f=>{
    const row=initial(f)
    if(variant.startsWith('withdrawn')){
      const old=f.make('withdraw','不再使用的旧记录','不再使用的旧记录',f.sessionId,800000)
      f.memory.forget(old.id,'收回',{confirm:'forget',withdrawal:true})
    }
    mock(search,final)
    const {part,reason,text}=await f.send(question)
    assert.equal(reason.kind,'completed',JSON.stringify(f.errors))
    assert.equal(wire.length,2)
    assert.equal(text,final)
    const tool=wire[0].tools.find(t=>t.function.name==='read_history').function
    assert.deepEqual(tool.parameters.properties.scope.enum,['search','expand'])
    assert.ok(!tool.parameters.properties.ref)
    assert.deepEqual(toolsOf(wire[1]),[])
    assert.ok(!has(wire[0],summary) && !has(wire,hidden))
    assert.ok(contentOf(wire[1]).includes(summary) && !has(wire,'香草茶'))
    const pending=wire[1].messages.filter(m=>m.tool_calls)
    assert.equal(pending.length,1)
    assert.equal(pending[0].reasoning_content,marker)
    if(variant.endsWith('high')) assert.equal(wire[1].reasoning_effort,'high')
    const visible=part.filter(e=>e.type==='assistant/message')
    assert.equal(visible.length,1)
    assert.equal(visible[0].data.usage.totalTokens,220)
    assert.ok(!part.some(e=>['tool/result','tool/call'].includes(e.type)))
    assert.equal(f.history.stats().queries,3) // 两次既有装配，另一次定向检索。
    assert.equal(f.ctx.get('ondra-relationship').read().interactions,1)
    assert.equal(f.ctx.get('ondra-filter-chain').stats().runs,1)
    const now=Date.now()
    const ledger=f.ctx.get('ondra-inject-dedupe').book.get(f.sessionId,now)
    assert.ok(!ledger.eventAt(now)) // 换词得到的候选不能擅自接管后续追问。
    assert.equal(f.history.historyWindowState().hourlyUsed,1)
    const messages=f.ctx.sessions.get(f.sessionId).deriveMessages()
    for(const s of [summary,'香草茶',preamble,marker,'录音']) assert.ok(!has(messages,s))
    f.memory.seal(row.id)
    mock('好。')
    assert.equal((await f.send('我去吃饭了。')).reason.kind,'completed')
    assert.equal(wire.length,1)
    for(const s of [summary,'香草茶',preamble,marker,'录音'])assert.ok(!has(wire,s))
  },{direct:variant.startsWith('direct'),high:variant.endsWith('high')})
  const root=path.join(dir,'sessions')
  const files=fs.readdirSync(root,{recursive:true}).map(p=>path.join(root,p)).filter(p=>fs.statSync(p).isFile())
  assert.ok(files.length)
  for(const file of files) for(const term of ['香草茶',summary,preamble,'录音'])
    assert.ok(!fs.readFileSync(file,'utf8').includes(term),term)
}

// 展开的是本轮已经送到模型的事件，编号只在工具参数里。中间节点可补回，私人原话不可读。
await fixture('matched','search',async f=>{
  const steps=[
    ['用户报名了南浦摄影大赛。','南浦摄影大赛报名时遇见老秦。','open'],
    ['用户补交了肖像授权书。','交完肖像授权书去了旧邮局。','milestone'],
    ['用户拿到优胜奖。','拿到优胜奖后喝了香草茶。','result'],
  ]
  const rows=steps.map(([text,raw],i)=>f.make('entry-'+i,text,raw,f.sessionId,300000-i*30000))
  f.ctx.get('ondra-memory-graph').events.attach(rows.map((row,line)=>({
    id:row.id,event:{line,stage:steps[line][2],offset:0,targets:[]}})),Date.now())
  mock({scope:'expand',ref:'A1'},final)
  const {reason,text}=await f.send('还记得南浦摄影大赛吗？')
  assert.equal(reason.kind,'completed',JSON.stringify(f.errors))
  assert.equal(text,final)
  assert.equal(wire.length,2)
  assert.ok(has(wire[0].messages,'南浦摄影大赛'))
  const tool=wire[0].tools.find(t=>t.function.name==='read_history').function
  assert.ok(tool.parameters.properties.ref.enum.includes('A1'))
  assert.match(tool.parameters.properties.ref.description,/第1条=A1/)
  assert.ok(!has(wire[0].messages,'第1条=A1'))
  assert.ok(!has(f.ctx.sessions.get(f.sessionId).deriveMessages(),'第1条=A1'))
  assert.deepEqual(toolsOf(wire[1]),[])
  assert.match(contentOf(wire[1]),/肖像授权书/)
  assert.match(contentOf(wire[1]),/优胜奖/)
  for(const s of ['老秦','旧邮局','香草茶'])assert.ok(!has(wire,s))
  assert.equal(f.history.historyWindowState().hourlyUsed,1)
})

for(const variant of ['off','legacy','search','empty','mixed','parallel','again','quote','other','expired','withdraw','switch','bad-wire','bad-start','unoffered','truncated','crisis']){
  const mode=variant==='unoffered'?'off':['off','legacy','search'].includes(variant)?variant:'verify'
  await fixture(variant,mode,async f=>{
    const row=initial(f)
    const ordinary={tool:'explain_memory_recall',input:{memoryId:'unknown',query:'测试'}}
    if(variant==='off') mock(final)
    if(variant==='crisis'){
      f.ctx.provide('ondra-crisis',{forAgent:()=>({holdRoleplay:true})})
      mock(final)
    }
    if(variant==='truncated') mock({input:search,truncated:true})
    if(variant==='legacy') mock({scope:'current'},final)
    if(variant==='search') mock(search,final)
    if(variant==='parallel') mock([search,search],final)
    if(variant==='again') mock(search,search)
    if(variant==='quote') mock(quote,final)
    if(variant==='empty') mock({scope:'search',terms:['缝纫机']},final)
    if(variant==='mixed') mock([search,ordinary],final)
    if(variant==='other') mock(ordinary,final)
    if(variant==='bad-wire') mock(search,'<｜｜DSML｜｜ calls>secret')
    if(variant==='bad-start') mock('<｜｜DSML｜｜ calls>secret')
    if(variant==='unoffered') mock(search)
    if(['expired','withdraw','switch'].includes(variant)) mock(search,()=>{
      if (variant==='switch') f.select('fixture-B')
      else if (variant==='withdraw') f.memory.forget(row.id,'收回',{confirm:'forget',withdrawal:true})
      else f.memory.seal(row.id)
      return original
    })
    const {reason,text,part}=await f.send(question)
    assert.equal(plan.length,0,variant)
    if(variant==='again'){
      assert.equal(wire.length,2)
      assert.deepEqual(toolsOf(wire[1]),[])
      assert.equal(f.history.historyWindowState().hourlyUsed,1)
    }
    if(['again','expired','withdraw','switch','bad-wire','bad-start','unoffered','truncated'].includes(variant)){
      assert.notEqual(reason.kind,'completed',variant)
      if(['unoffered','bad-start','truncated'].includes(variant)){
        assert.equal(wire.length,1)
        assert.equal(f.history.historyWindowState().hourlyUsed,0)
      }
      assert.equal(text,'')
      assert.ok(!has(part,'香草茶') && !has(part,'DSML'))
      return
    }
    assert.equal(reason.kind,'completed',JSON.stringify(reason))
    assert.equal(toolsOf(wire[0]).includes('read_history'),!['off','crisis'].includes(variant))
    if(variant==='legacy')assert.ok(contentOf(wire[1]).includes(summary))
    if(variant==='empty')assert.deepEqual(toolsOf(wire[1]),[])
    if(['mixed','parallel','quote'].includes(variant)){
      assert.equal(f.history.historyWindowState().hourlyUsed,0,variant)
      assert.equal(wire.length,2)
      assert.deepEqual(toolsOf(wire[1]),[])
      assert.equal(contentOf(wire[1]),'')
      assert.equal(text,final)
    }
    if(variant==='other')assert.ok(part.some(e=>e.type==='tool/result'))
    if(variant==='search'){
      assert.ok(contentOf(wire[1]).includes(summary))
      assert.deepEqual(toolsOf(wire[1]),[])
    }
    assert.ok(!has(wire,'香草茶')&&!has(wire,hidden))
  })
}
console.log('Verified DSH/Magpie read_history isolation, replay, usage, gating, invalidation and ordinary tools in 22 scenarios.')
