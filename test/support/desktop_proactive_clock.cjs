// Keep actual Clock.every scheduling, with compressed polling and a reproducible local afternoon.
const realNow = Date.now.bind(Date);
const day = process.env.ONDRA_FIXTURE_MODE === 'quiet' ? '2026-12-07T18:00:00Z' : '2026-12-08T05:00:00Z';
const offset = Date.parse(day) - realNow();
let advance = 0;
Date.now = () => realNow() + offset + advance;
const every = global.setInterval;
global.setInterval = (fn, ms, ...args) => {
    if (ms !== 60000) return every(fn, ms, ...args);
    const mode = process.env.ONDRA_FIXTURE_MODE;
    if (!mode?.startsWith('deadline') && mode !== 'damaged-life-on-resume') return every(fn, 1400, ...args);
    const fs = require('node:fs'), file = process.env.ONDRA_HOME + '/fixture-minutes';
    return every(function (...params) {
        if (fs.existsSync(file)) advance = Number(fs.readFileSync(file,'utf8')) * 60000;
        fn.apply(this,params);
    }, 1400, ...args);
};
// The bundled agent may only reach this test's own model endpoint.
const originalFetch = global.fetch;
global.fetch = (url, options) => {
    const target = new URL(url instanceof Request ? url.url : url);
    if (process.env.ONDRA_DEMO === '1' && target.hostname === '127.0.0.1' && target.pathname.startsWith('/v1/')) {
        return originalFetch(process.env.ONDRA_FIXTURE_ENDPOINT + target.pathname, options);
    }
    if (target.origin !== process.env.ONDRA_FIXTURE_ENDPOINT) throw new Error('fixture blocks external network');
    return originalFetch(url, options);
};
