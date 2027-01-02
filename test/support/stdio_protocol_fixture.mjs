import fs from 'node:fs';
import path from 'node:path';
import readline from 'node:readline';

const root = process.env.FIXTURE_HOME;
if (!root || root !== process.env.HOME) throw new Error('fixture requires isolated HOME');
const tracePath = path.join(root, 'protocol.jsonl');
const sessionsPath = path.join(root, 'sessions.json');
const attemptsPath = path.join(root, 'attempts.json');
const attempt = fs.existsSync(attemptsPath) ? JSON.parse(fs.readFileSync(attemptsPath)) + 1 : 1;
fs.writeFileSync(attemptsPath, JSON.stringify(attempt));
const scenario = process.env.FIXTURE_SCENARIO;
const loaded = new Map();
let initialized = false;
let terminating = false;

function trace(event, fields = {}) {
  fs.appendFileSync(tracePath, JSON.stringify({ event, pid: process.pid, attempt, ...fields }) + '\n');
}
function write(frame) {
  process.stdout.write(JSON.stringify({ jsonrpc: '2.0', ...frame }) + '\n');
}
function result(id, value = {}) {
  write({ id, result: value });
}
function fail(id, message, code = -32000) {
  write({ id, error: { message, code } });
}
function event(sessionId, type, data = {}, time = '2026-01-01T00:00:00Z') {
  write({ method: 'session.event', params: { sessionId, event: { type, time, data } } });
}
let messageSeq = 0;
function message(sessionId, text, usage) {
  // 发行内核给每条消息一个 `randomUUID`，助手编号在 `data.message.id`。
  // fixture 用递增的稳定号取代随机号，让离线用例能断言编号归属。
  // `no-message-id` 场景模拟不给编号的旧内核：这一轮不写助手关联。
  const id = scenario === 'no-message-id' ? undefined : 'amsg-' + (++messageSeq);
  event(sessionId, 'assistant/message', {
    message: { id, content: [{ type: 'reasoning', text: 'private reasoning' }, { type: 'text', text }], usage },
  }, '2026-01-01T00:00:02Z');
}
function sessions() {
  return fs.existsSync(sessionsPath) ? JSON.parse(fs.readFileSync(sessionsPath)) : {};
}

trace('start', {
  home: process.env.HOME,
  dshHome: process.env.DSH_HOME,
  path: process.env.PATH,
  marker: process.env.FIXTURE_MARKER,
  cwd: process.cwd(),
  workspaceRoot: process.env.ONDRA_WORKSPACE_ROOT,
  args: process.argv.slice(2),
});
process.on('exit', code => trace('exit', { code }));
process.on('SIGTERM', () => {
  if (terminating) return;
  terminating = true;
  trace('terminate');
  const delay = Number(process.env.FIXTURE_EXIT_DELAY_MS ?? 0);
  // No stdout is pending on a forced stop: exit synchronously so a loaded host
  // cannot push the child past the transport's kill timeout (SIGKILL skips the
  // exit trace and makes retirement assertions flaky).
  if (delay > 0) setTimeout(() => process.exit(0), delay);
  else process.exit(0);
});

const lines = readline.createInterface({ input: process.stdin });
lines.on('line', line => {
  const { id, method, params } = JSON.parse(line);
  trace('request', { id, method, params });
  if (method === 'initialize') {
    if (scenario === 'reject-initialize-once' && attempt === 1) {
      fail(id, 'initialize rejected');
      return;
    }
    if (scenario === 'hang-initialize-once' && attempt === 1) return;
    if (scenario === 'exit-initialize-once' && attempt === 1) {
      process.stderr.write('fixture initialization crash\n');
      process.exit(23);
    }
    const initialize = () => {
      initialized = true;
      process.stdout.write('not-json\n{"method":42}\n');
      process.stderr.write('(node:1) ExperimentalWarning: fixture warning\n');
      const capabilities = { identifiedTurns: true };
      if (scenario === 'persona' && params.capabilities?.ondraPersona) {
        capabilities.ondraPersonaId = attempt === 1 ? 'other' : 'hero';
      }
      if (scenario === 'status-events' && params.capabilities?.ondraStatusEvents) {
        capabilities.ondraStatusEvents = true;
      }
      result(id, { protocolVersion: 1, capabilities });
    };
    if (scenario === 'gate-initialize') {
      // Let the test release the handshake after asserting that callers are
      // still waiting. A fixed timer turns into a scheduling race when the
      // full suite loads the host.
      const release = path.join(root, 'release-initialize');
      const wait = () => {
        if (fs.existsSync(release)) initialize();
        else setTimeout(wait, 5);
      };
      wait();
    } else initialize();
    return;
  }
  if (method === 'shutdown') {
    trace('shutdown');
    if (scenario === 'fail-shutdown') {
      fail(id, 'shutdown rejected');
      return;
    }
    if (scenario === 'hang-shutdown') return;
    result(id, {});
    // A real SDK kernel flushes its final session state after replying and
    // before exiting. Keep a small gap so tests can prove `close()` waits.
    setTimeout(() => process.exit(0), Number(process.env.FIXTURE_SHUTDOWN_DELAY_MS ?? 0));
    return;
  }
  if (!initialized) {
    fail(id, 'initialize must complete first');
    return;
  }
  if (method === 'session/working-directory/get') {
    result(id, { cwd: process.cwd() });
    return;
  }
  if (method === 'session/resume') {
    if (scenario === 'reject-resume-once' && attempt === 2) {
      fail(id, 'resume rejected');
      return;
    }
    const history = sessions()[params.sessionId];
    if (!history) {
      fail(id, 'session not found');
      return;
    }
    loaded.set(params.sessionId, history);
    message(params.sessionId, 'replayed history must not become a new reply', { inputTokens: 900, outputTokens: 900 });
    result(id, { sessionId: params.sessionId });
    return;
  }
  if (method === 'session/cancel') {
    const expected = 'msg-' + loaded.get(params.sessionId)?.length;
    if (params.messageId !== expected) return result(id, {status: 'not-current'});
    event(params.sessionId, 'turn/end', {messageId: expected, reason: {kind: 'aborted'}});
    return result(id, {status: 'cancelled'});
  }
  if (method === 'ondra/memory/archive') {
    result(id, params.action === 'list' ? {items: []} : {restored: false});
    return;
  }
  if (method === 'ondra/model/warmup') {
    if (scenario === 'status-events') {
      write({ method: 'ondra.status.changed', params: { changed: ['memory', 'emotion'] } });
      write({ method: 'ondra.status.changed', params: { changed: ['relationship'] } });
      write({ method: 'ondra.status.changed', params: { changed: 'memory' } });
      write({ method: 'ondra.status.changed', params: { changed: ['unknown'] } });
    }
    if (scenario === 'warmup-hang') return;
    if (scenario === 'warmup-empty') return fail(id, '模型预热没有返回正文');
    if (scenario === 'warmup-error') return fail(id, 'warmup failed');
    result(id, {ready: true});
    return;
  }
  if (method !== 'session/prompt') {
    fail(id, `unsupported method: ${method}`, -32601);
    return;
  }
  const sessionId = params.sessionId;
  const saved = sessions();
  if (saved[sessionId] && !loaded.has(sessionId)) {
    fail(id, 'session/resume required after restart');
    return;
  }
  const text = params.contentBlocks.find(block => block.type === 'text')?.text ?? '';
  const previous = loaded.get(sessionId) ?? [];
  const history = [...previous, text];
  loaded.set(sessionId, history);
  saved[sessionId] = history;
  fs.writeFileSync(sessionsPath, JSON.stringify(saved));
  if (text === 'hang-prompt') return;
  if (text === 'rpc-error') {
    fail(id, 'prompt rejected', 403);
    return;
  }
  if (text === 'exit-prompt') {
    process.stderr.write('fixture prompt crash\n');
    process.exit(17);
  }
  result(id, { messageId: 'msg-' + history.length });
  if (text !== 'after-reminder') event(sessionId, 'turn/start', {messageId: 'msg-' + history.length});
  if (text === 'hang-turn') return;
  if (text === 'after-reminder') {
    message(sessionId, 'unmatched tail of an already running reminder');
    event(sessionId, 'turn/start', {messageId: 'scheduled'});
    message(sessionId, 'scheduled answer belongs to the reminder');
    event(sessionId, 'turn/end', {messageId: 'scheduled', reason: {kind: 'completed'}});
    event(sessionId, 'turn/start', {messageId: 'msg-' + history.length});
  }
  if (text === 'chat-bubbles') {
    message(sessionId, '先看看。');
    event(sessionId, 'assistant/message', { message: { id: 'amsg-' + (++messageSeq), content: [
      { type: 'reasoning', text: 'private reasoning' },
      { type: 'text', text: '找到了。' },
      { type: 'text', text: '\n就在窗台上。' },
    ] } });
    event(sessionId, 'turn/end', { messageId: 'msg-' + history.length, reason: { kind: 'completed' } });
    return;
  }
  if (text === 'msg69-white-compensate') {
    // B3：第一条助手消息含一个纯空白正文块（显示与编号都应丢弃它），第二条
    // 助手消息不给编号（旧/混合内核）。若编号侧仍把空白块算一段、又只按整轮
    // 总数折叠，就会把第二条的气泡认到第一条的分段上（误绑）。
    event(sessionId, 'assistant/message', { message: { id: 'amsg-A', content: [
      { type: 'text', text: 'X1' },
      { type: 'text', text: '  ' },
    ] } });
    event(sessionId, 'assistant/message', { message: { content: [{ type: 'text', text: 'Y1' }] } });
    event(sessionId, 'turn/end', { messageId: 'msg-' + history.length, reason: { kind: 'completed' } });
    return;
  }
  if (text === 'msg69-white-solo') {
    // B4：只有一条含空白块的助手消息。空白块在显示与编号两侧同样被丢弃，
    // 真实块 X1 仍应领到编号，不再整轮静默丢失。
    event(sessionId, 'assistant/message', { message: { id: 'amsg-A', content: [
      { type: 'text', text: 'X1' },
      { type: 'text', text: '  ' },
    ] } });
    event(sessionId, 'turn/end', { messageId: 'msg-' + history.length, reason: { kind: 'completed' } });
    return;
  }
  if (text === 'partial-hang') {
    message(sessionId, 'partial');
    return;
  }
  if (text === 'exit-turn') {
    message(sessionId, 'partial');
    setTimeout(() => process.exit(19), 30);
    return;
  }
  if (text === 'api-error' || text === 'partial-error') {
    event(sessionId, 'assistant/reasoning', { delta: 'must stay private' });
    if (text === 'partial-error') message(sessionId, 'partial');
    event(sessionId, 'turn/end', { reason: { kind: 'error', error: { message: 'API quota exceeded', code: 'quota_exceeded' } } });
    return;
  }
  if (text === 'usage') {
    event(sessionId, 'step/start');
    event('another-session', 'step/start', {}, '2026-01-01T00:00:01Z');
    message('another-session', 'unrelated reply', { inputTokens: 999, outputTokens: 999 });
    message(undefined, 'missing session', { inputTokens: 888, outputTokens: 888 });
    event('another-session', 'turn/end', { reason: { kind: 'error', error: { message: 'unrelated failure' } } });
    message(sessionId, 'reply:usage', { inputTokens: 10, outputTokens: 20, cacheReadTokens: 5 });
  } else {
    message(sessionId, text === 'history' ? previous.join('|') : `reply:${text}`);
  }
  event(sessionId, 'turn/end', { reason: { kind: 'completed' } });
  if (text === 'exit-idle') setTimeout(() => process.exit(21), 30);
});
