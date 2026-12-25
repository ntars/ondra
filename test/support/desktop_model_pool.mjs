import assert from 'node:assert/strict';
import {setTimeout as delay} from 'node:timers/promises';
import {desktopPool} from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-magpie/lib/desktop-pool.js';
import {MagpieService, completeConfig} from '../../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-magpie/lib/index.js';

const keys = JSON.parse(process.env.FIXTURE_KEYS);
const local = {available: true, port: 23456, models:['local-fixture'], contextWindow:4096};
const channels = keys.map((env, i) => desktopPool({...env, ONDRA_DESKTOP_ROLE:'role-'+i}, () => local));
const order=[];
let running=0, peak=0, open;
const hold = new Promise(resolve => open=resolve);
let withdrawn = false;
const models = channels.map((pool, n) => new MagpieService({
    settings: completeConfig({mode:'builtin', maxAttempts:1}).config,
    pool,
    projectRequest(request) {
        if (n===3 && withdrawn) throw new Error('withdrawn');
        return request;
    },
    getBranch: key => key==='user-api' ? {
        available: true,
        async complete(request, onDelta) {
            order.push(n);
            peak = Math.max(peak,++running);
            if (n<2) await hold;
            await delay(4);
            running--;
            onDelta('answer-'+n);
            return {text:'answer-'+n};
        },
    } : undefined,
}));
const send = (i, signal) => models[i].complete({desktopCall:{}, prefer:'user-api', messages:[{role:'user',content:'synthetic'}], signal});
try {
    const first = [send(0),send(1)];
    for(let i=0; i<100 && running < 2; i++) await delay(10);
    assert.equal(running,2);
    const abort = new AbortController();
    const cancelled = assert.rejects(send(2,abort.signal), {name:'AbortError'});
    const removed = assert.rejects(send(3),/withdrawn/);
    const rest = models.slice(4).map((_,i) => send(i+4));
    await delay(80);
    assert.equal(order.length,2);
    abort.abort();
    await cancelled;
    withdrawn=true;
    open();
    const result = await Promise.all([...first,removed,...rest]);
    assert.equal(peak,2);
    assert.equal(order[2],19);
    assert.equal(order.includes(2) || order.includes(3),false);
    assert.equal(result.at(-1).text,'answer-19');

    const host=await channels[0].acquire('llamacpp',{});
    assert.equal(host.shared,undefined);
    let admitted=false;
    const queued=channels[1].acquire('llamacpp',{}).then(s=>{admitted=true; return s;});
    await delay(35);
    assert.equal(admitted,false);
    host.release();
    const guest=await queued;
    assert.deepEqual(guest.shared,{port:23456,model:'local-fixture',context:4096});
    guest.release();
    channels[0].close();
    await delay(25);
    const next=await channels[2].acquire('llamacpp',{});
    assert.equal(next.shared,undefined);
    next.release();
    // A disconnected process releases a slot without needing a final message.
    await channels[3].acquire('user-api',{});
    const second=await channels[4].acquire('user-api',{});
    const waiting=channels[5].acquire('user-api',{});
    channels[3].close();
    (await waiting).release();
    second.release();
} finally {
    for (const channel of channels) channel.close();
}
