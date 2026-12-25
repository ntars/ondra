import assert from 'node:assert/strict';
import test from 'node:test';
import { createInspection } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/turn-inspection.js';

const ctx = {
    get(name) {
        if (name === 'ondra-emotion-core') return {
            state: () => assert.fail('observation must not advance the clock'),
            snapshot: () => ({axes:{tension: 23, energy: 56}}),
        };
        if (name === 'ondra-inject-dedupe') return {
            recallContext: () => ({summary:{entries: 2, suppressed: 1}, recallText: '私密记忆'}),
        };
    },
};
function inspect(observer, session, id, turn) {
    observer.event(session, {type: 'turn/start', data:{turn, messageId:id}});
    return observer.current(session, turn);
}
const request = {
    sessionId:'one', signal:new AbortController().signal,
    system: '人设文本\napiKey: sk-fake-key-1234567',
    provider:'test', model:'model', headers:{authorization:'Bearer never-send-this'},
    messages:[
        {role:'user', content:[{type:'text', text:'测试语句'}, {type:'image', data:'attachment-body'}]},
        {role:'user', source:{kind:'runtime-context'}, content:[{type:'text', text:'上下文：私密记忆'}]},
        {role:'assistant',content:[{type:'reasoning',text:'not-a-text-block'}]},
    ],
};
const reply = {
    blocks: () => [{type:'text', text:'原始回答'}, {type:'reasoning',text:'private-reasoning'}],
    finish:{kind:'stop'}, usage:{inputTokens:123, outputTokens:22},
};
test('只报告同一会话中指定消息的本轮情况，摘要不含用户文本或命中片段', () => {
    const observer = createInspection(ctx);
    const first = {id:'one'}, second = {id:'two'};
    const reports = [];
    observer.watch(first, 'm', 'summary', event => reports.push(event));
    assert.equal(inspect(observer, second, 'm', 9), undefined);
    assert.equal(inspect(observer, first, 'proactive', 9), undefined);
    const current = inspect(observer, first, 'm', 10);
    assert.equal(observer.current(first, 9), undefined);
    current.request(request);
    observer.dispatched(request);
    current.reply(reply);
    current.filter({
        steps:[{step:'emotion-consistency', beforeChars:12, afterChars:0,
            hits:[{kind:'label-statement',sample:'不该出现'}]}],
        needsRegenerate:true, originalChars:12, finalChars:0,
    }, 'friend', '私密回答');
    assert.equal(reports[0].memory.inRequest,true);
    assert.equal(reports[0].emotion.energy,56);
    assert.equal(reports[1].inputTokens,123);
    assert.equal(reports[2].regenerate,true);
    assert.deepEqual(reports[2].steps[0].hits,['label-statement']);
    current.review({verdict:'degraded', reason:'调用中断，私密信息', feedback:'原始回答'},false);
    assert.equal(reports[3].reason, 'gateway-error');
    assert.doesNotMatch(JSON.stringify(reports), /私密|不该出现|原始回答|测试语句|人设文本|attachment-body|fake-key/);
    observer.event(first, {type:'turn/end',data:{turn:10}});
    assert.equal(observer.current(first,10),undefined);
    assert.equal(inspect(observer, first,'m',11),undefined);
});
test('单轮原文只取文本，区分计划与实际请求，观察失败不能打断回复', () => {
    const observer = createInspection(ctx);
    const session = {id:'one'};
    const reports = [];
    observer.watch(session,'m','content', event => reports.push(event));
    const current = inspect(observer,session,'m',2);
    current.request(request);
    observer.dispatched({...request, messages:request.messages.filter(message => !message.source)});
    current.reply(reply);
    assert.equal(reports[0].memory.inRequest,false);
    assert.equal(reports[0].recall,undefined);
    assert.match(reports[0].input,/测试语句/);
    assert.match(reports[0].system,/人设文本/);
    assert.equal(reports[1].raw,'原始回答');
    assert.doesNotMatch(JSON.stringify(reports),/attachment-body|fake-key|private-reasoning|never-send|not-a-text-block/);
    observer.watch(session,'n','content', () => { throw new Error('closed'); });
    const detached = inspect(observer,session,'n',3);
    assert.doesNotThrow(() => detached.request(request));
    assert.doesNotThrow(() => observer.dispatched(request));
    assert.doesNotThrow(() => detached.filter(null));
    assert.doesNotThrow(() => detached.reply(reply));
});
test('只检查撤回处理后的消息，合并开头指令；同轮转发和过期调用不重复记录', () => {
    const observer = createInspection(ctx);
    const session = {id:'one'};
    const reports = [];
    observer.watch(session,'m','content', event => reports.push(event));
    const current = inspect(observer,session,'m',2);
    const initial = {...request, provider:'magpie', system:'已撤回'};
    current.request(initial);
    observer.dispatched({...initial, sessionId:'two'});
    observer.dispatched({...initial, signal:new AbortController().signal});
    assert.deepEqual(reports, []);
    const projected = {...initial, system:'总规则', messages:[
        {role:'system',content:[{type:'text',text:'人'}, {type:'text',text:'设'}]},
        {role:'system',content:[{type:'text',text:'指令'}]},
        {role:'user', content:[{type:'text',text:'你好'}, {type:'text',
            text:'[File "file-name" (21 bytes, sha256:ab12cd34): verbatim read-only copy saved at local-path.]'}]},
        {role:'developer',content:[{type:'text',text:'后续更新'}]},
    ], tools:[{name:'read_history',deferLoading:true}, {name:'other'}]};
    observer.dispatched(projected);
    observer.dispatched({...projected, provider:'magpie-user-api', model:'actual-model'});
    current.reply(reply);
    const [details, route] = reports;
    assert.equal(details.system,'总规则\n\n人设\n\n指令');
    assert.equal(details.systemChars,details.system.length);
    assert.equal(details.messages,2);
    assert.equal(details.input,'〔用户〕你好\n〔指令更新〕后续更新');
    assert.equal(details.tools,1);
    assert.equal(details.historyTool,false);
    assert.equal(route.model,'actual-model');
    current.request(initial,true);
    observer.event(session,{type:'turn/end',data:{turn:2}});
    observer.dispatched(initial);
    current.reply(reply);
    assert.deepEqual(reports.map(report => report.stage),['request','route','response']);
    assert.doesNotMatch(JSON.stringify(reports), /已撤回|私密记忆|local-path|file-name|ab12cd34/);
});
