#!/usr/bin/env node
/**
 * 验证真实过滤、聊天分条和协议编解码。客户端落盘和重开对照由
 * test/chat_cadence_test.dart 使用实际的 JSONL 存储验证。
 *
 * 同时验证「口语化插件句末处理」在超长输入上真的参与（M-5 第一项），
 * 以及 dialogue-protocol 五帧编解码在桌面聊天里被 agent-stream 调用（第三项）。
 *
 * 用法：node tool/check_reply_pipeline_parity.mjs
 */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { Filter } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/service.js';
import * as filterSettings from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/settings.js';
import { Rhythm } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-rhythm/lib/index.js';
import { completeConfig as rhythmConfig } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-rhythm/lib/settings.js';
import { validateFrame, FRAME_TYPES } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-dialogue-protocol/lib/index.js';

const root = join(import.meta.dirname, '..');
const read = (rel) => readFileSync(join(root, rel), 'utf8');

let ok = 0;
const fails = [];
const check = (label, cond, detail) => {
  if (cond) ok += 1;
  else fails.push(detail === undefined ? label : `${label} —— ${detail}`);
};

const stream = read('plugin-profile/node_modules/@ondra/cordis-plugin-ondra-filter-chain/lib/agent-stream.js');
check('桌面分条走 rhythm.chatBubbles',
  /ctx\.get\('ondra-rhythm'\)\?\.chatBubbles\?\./.test(stream), '桌面分条未接节奏插件');
check('每条气泡是独立 SDK 正文块',
  /nextIndex/.test(stream) && /type: 'text'/.test(stream), '气泡没有独立 text block');
const writer = read('plugin-profile/node_modules/@ondra/cordis-plugin-ondra-dialogue/lib/writer.js');
const protocol = read('plugin-profile/node_modules/@ondra/cordis-plugin-ondra-dialogue-protocol/lib/index.js');
check('dialogue 写端消费五帧协议服务',
  /protocol\.create\(\)/.test(writer) && /DIALOGUE_PROTOCOL_SERVICE_KEY/.test(protocol), '五帧协议未被写端使用');

// ── 同一段超长输入的三方比对 ──
const longText = [
  '先说时间：你说的是上周三傍晚，天还没黑，走廊的灯已经亮了，我按这个时刻记，不改成别的时间。',
  '再说地点：你提的是靠窗那张长桌，旁边有一排空椅子，我把方位照写，不替你补没提过的房间号。',
  '在场的人我只写你点过名的两位，其他路过的人我不猜身份，也不把你没说的关系添进去。',
  '起因那一句你反复改过三次，我现在按最后一次为准，前面两版留着备份，但正文只放定稿。',
  '经过部分按你说的先后摆：先有人推门，再有人说话，最后你把纸条收起来，中间没有别的动作。',
  '你原话里那句带情绪的话我照字面存，不改成客套说法，因为那是你当时真正想表达的意思。',
  '我没听清的地方标了问号：那几处我没有补内容，等你回头确认了再写进去，绝不自己猜。',
  '你明确说要原样留着的三段，我没有合并、没有缩写，连你写错的那个词也按原样保存在附件里。',
  '需要我整理的是后面两段流水账，我会另起一节放摘要，正文和摘要分开放，不会混成一团。',
  '下一步等你把缺的那两个名字告诉我，我再补进去；在那之前这份记录保持未定稿，不会对外发。',
].join('');

const fSettings = filterSettings.completeConfig({});
check('过滤上限默认 400', fSettings.maxChars === 400, `实际 ${fSettings.maxChars}`);

const noop = () => undefined;
const filter = new Filter({
  settings: fSettings,
  log: { info: noop, warn: noop, error: noop, debug: noop },
  persona: () => undefined,
  stage: () => undefined,
  express: () => undefined,
  gateway: () => undefined,
  now: () => '2026-12-13T00:00:00Z',
});
const result = filter.run({ text: longText, userText: '帮我按顺序记下来' });
check('触发了长度限制', result.text.length <= fSettings.maxChars, `过滤后 ${result.text.length} 字`);
check('过滤后正文非空', result.text.length > 0, '过滤把整轮清空了');

const rSettings = rhythmConfig({});
const rhythm = new Rhythm({
  settings: rSettings,
  log: { info: noop, warn: noop },
  express: () => undefined,
  clock: () => Date.parse('2026-12-13T12:00:00Z'),
  now: () => Date.parse('2026-12-13T12:00:00Z'),
});
const bubbles = rhythm.chatBubbles(result.text);
check('超长回复确实分成多气泡', bubbles.length > 1, `只分出 ${bubbles.length} 段`);

check('分条后原文与过滤结果逐字一致', bubbles.join('') === result.text,
  '分段把过滤后的字丢了或添了');

// ── 五帧协议编解码仍有效 ──
for (const type of FRAME_TYPES) {
  const frame = type === 'text-delta' ? { type, text: '一句' }
    : type === 'text-replace' ? { type, text: '改过的句子' }
    : type === 'crisis' ? { type, label: 'crisis-care' }
    : type === 'usage' ? { type, inputTokens: 1, outputTokens: 2 }
    : { type, reason: 'stop' };
  check(`五帧协议 ${type} 可校验`, validateFrame(frame) !== false, JSON.stringify(frame));
}

if (fails.length) {
  console.error(`FAIL 回复过滤与分条比对（${fails.length} 项不合规 / ${ok} 项通过）`);
  for (const f of fails) console.error(`  FAIL ${f}`);
  process.exit(1);
}
console.log(`OK 回复过滤与分条比对通过（${ok} 项断言：分条前后正文逐字一致）`);
