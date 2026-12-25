import assert from 'node:assert/strict'
import { DatabaseSync } from 'node:sqlite'
import { test } from 'node:test'

import { RelationshipService } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-relationship/lib/service.js'
import { completeConfig } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-relationship/lib/settings.js'
import { DAY_MS as DAY, localDayOf } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-relationship/lib/types.js'
import { SqliteStore } from '../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-store-sqlite/lib/port.js'

const start = Date.UTC(2026, 0, 1)

test('承诺按确认日分角色计奖，跨午夜延迟、超额、重放和写入失败都不制造互动', t => {
  const f = fixture(t, '', new Date(2026, 1, 7, 23, 59).getTime())
  let service = f.boot()
  const at = f.now()
  service.recordExchange('first', 'photo', false, at, 8)
  f.db.exec('UPDATE relationship SET trust = 0.40')
  const before = service.read()
  const event = {personaId:'first', replyKey:'photo', party:'user', outcome:'kept', promiseId:'p1', at}
  f.advance(120000)
  f.switchTo('second')
  const other = service.recordExchange('second', 'other')
  const close = () => true
  for (const override of [{replyKey:'unknown'}, {personaId:'second'}, {party:'self'}, {outcome:'fake'}]) {
    assert.equal(service.recordPromise({...event,...override}, () => assert.fail()),false)
  }
  assert.equal(service.recordPromise(event, () => false),false)
  f.db.exec("CREATE TABLE closed (id TEXT); CREATE TRIGGER busy BEFORE INSERT ON relationship_promise BEGIN SELECT RAISE(ABORT,'busy'); END")
  assert.throws(() => service.recordPromise(event, () => { f.db.exec("INSERT INTO closed VALUES ('p1')"); return true }))
  assert.equal(f.db.prepare('SELECT count(*) AS n FROM closed').get().n,0)
  assert.deepEqual(service.read('owner:first'),before)
  f.db.exec('DROP TRIGGER busy')
  assert.ok(service.recordPromise(event, close))
  service = f.boot()
  assert.equal(service.recordPromise(event, () => assert.fail()),false)
  assert.equal(Math.round(service.read('owner:first').trust * 100),42)
  for (const id of ['p2','p3','p4']) {
    assert.ok(service.recordPromise({...event,promiseId:id,party:'shared'},close))
  }
  assert.equal(Math.round(service.read('owner:first').trust * 100),46)
  for (const [outcome,points] of [['minor',46],['moderate',44],['severe',39],['kept',41]]) {
    assert.ok(service.recordPromise({...event,at:f.now(),promiseId:outcome,outcome},close))
    assert.equal(Math.round(service.read('owner:first').trust * 100),points)
  }
  assert.deepEqual({...service.read('owner:first'),trust:before.trust},before)
  assert.deepEqual(service.read(),other)
  assert.equal(service.recordPromise({...event,at:f.now(),promiseId:'p4'}, () => assert.fail()),false)
})

function fixture(t, sql = '', from = start) {
  const db = new DatabaseSync(':memory:')
  const store = new SqliteStore(db, ':memory:', ':memory:', {}, false)
  t.after(() => store.close())
  if (sql) db.exec(sql)
  let at = from
  let active = 'first'
  const warnings = []
  function boot(options = {}) {
    const service = new RelationshipService({
      store,
      log: { info() {}, warn(...args) { warnings.push(args.join(' ')) } },
      settings: completeConfig(options),
      now: () => at,
      activePersona: () => active,
    })
    assert.equal(service.ensure(), options.enable !== false, warnings.join('\n'))
    return service
  }
  return {
    db, store, boot, warnings, now: () => at,
    advance(ms = DAY) { at += ms },
    switchTo(id) { active = id },
  }
}

// These are the columns shipped in 1.0.4. Keep the original view, including its column order.
const five = `
  CREATE TABLE relationship (
    peer_id TEXT PRIMARY KEY NOT NULL, trust REAL NOT NULL DEFAULT 0.05,
    stage INTEGER NOT NULL DEFAULT 1, known_days INTEGER NOT NULL DEFAULT 0,
    stage_since INTEGER NOT NULL DEFAULT 0, first_seen_at INTEGER NOT NULL DEFAULT 0,
    updated_at INTEGER NOT NULL DEFAULT 0
  ) STRICT;
  CREATE VIEW v_relationship AS SELECT peer_id, trust, stage, known_days, stage_since, first_seen_at, updated_at FROM relationship;
  INSERT INTO relationship VALUES ('owner', 0.57, 4, 48, ${start - DAY}, ${start - 48 * DAY}, ${start - 6000});
  CREATE TABLE relationship_daily (
    key TEXT PRIMARY KEY NOT NULL, peer_id TEXT NOT NULL, day TEXT NOT NULL,
    trust_gain REAL NOT NULL, proactive_used INTEGER NOT NULL, last_proactive_at INTEGER NOT NULL,
    last_spoke_at INTEGER NOT NULL, last_reply_key TEXT NOT NULL, updated_at INTEGER NOT NULL
  ) STRICT;
  INSERT INTO relationship_daily VALUES ('owner|2026-01-01', 'owner', '2026-01-01', 0.06, 1, 1, 2, 'already', 3);
`
const seven = `
  CREATE TABLE emotion_relation_state (
    id TEXT PRIMARY KEY NOT NULL, affection REAL NOT NULL, trust REAL NOT NULL,
    intimacy REAL NOT NULL, interactions INTEGER NOT NULL, first_met_at INTEGER NOT NULL,
    stage TEXT NOT NULL, stage_entered_at INTEGER NOT NULL, sacrifice INTEGER NOT NULL,
    settled_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
  ) STRICT;
  INSERT INTO emotion_relation_state VALUES ('singleton', 0.67, 0.41, 0, 89,
    ${start - 70 * DAY}, 'settled', ${start - 5 * DAY}, 1, ${start - DAY}, ${start - 10000});
`

test('后台角色先醒也不能认领未标注角色的旧关系和日额', t => {
  const f = fixture(t, five)
  const env = process.env
  for (const key of ['ONDRA_DESKTOP_ROLE', 'ONDRA_DESKTOP_PRIVATE_STATE']) {
    const old = env[key]
    t.after(() => { if (old === undefined) delete env[key]; else env[key] = old })
  }
  env.ONDRA_DESKTOP_ROLE = 'second'
  env.ONDRA_DESKTOP_PRIVATE_STATE = '1'
  f.switchTo('second')
  const other = f.boot()
  assert.equal(other.peerId, 'owner:second')
  assert.notEqual(other.snapshot().trust, 0.57)
  assert.throws(() => other.peerFor('first'), /不一致/)
  other.recordExchange('second', 'new')
  env.ONDRA_DESKTOP_ROLE = 'first'
  env.ONDRA_DESKTOP_PRIVATE_STATE = '0'
  f.switchTo('first')
  const original = f.boot()
  assert.equal(original.snapshot().trust, 0.57)
  assert.equal(original.checkProactive().reason, '今日额度用完')
  assert.equal(original.peerId, 'owner')
})

test('两份旧档同时存在时保留面板原值，只补缺项，保留日额、零值和未改写的旧表', t => {
  const f = fixture(t, five + seven)
  const original = f.db.prepare('SELECT * FROM emotion_relation_state').get()
  const service = f.boot()
  const saved = service.snapshot()
  assert.deepEqual(saved, {
    peerId: 'owner', personaId: 'first', stage: 4, stageLabel: '相知',
    trust: 0.57, affection: 0.67, intimacy: 0, familiarity: 0.55, interactions: 89,
    contactDays: 0, lastActiveDay: localDayOf(start - 6000), segmentUnits: 0, segmentActiveMs: 0, heartTalks: 0,
    knownDays: 48, firstSeenAt: start - 48 * DAY, stageSince: start - DAY, updatedAt: start - 6000,
  })
  assert.equal(service.checkProactive().reason, '今日额度用完')
  assert.deepEqual(service.touch(undefined, 'already'), service.read())
  assert.deepEqual(service.snapshot(), saved)
  const next = service.recordExchange('first', 'another', false, f.now(), 8)
  assert.ok(next.familiarity > saved.familiarity, '旧日额不再阻止普通交流成长')
  assert.ok(next.trust >= saved.trust)
  assert.equal(next.interactions, 90)
  assert.deepEqual(f.boot().read(), next)
  assert.deepEqual(f.db.prepare('SELECT * FROM emotion_relation_state').get(), original)
  assert.equal(f.db.prepare('SELECT stage_label FROM v_relationship').get().stage_label, saved.stageLabel)
  f.switchTo('second')
  assert.equal(service.read().interactions, 0)
  assert.equal(service.checkProactive().reason, '还不熟')
  service.touch()
  f.switchTo('first')
  assert.deepEqual(f.boot().read(), next)
})

test('只有旧七阶时换算里程碑，保留真实读数，重启不重新导入', t => {
  const labels = ['初识', '熟络', '亲近', '相知', '相知', '相知', '深厚']
  for (const [index, stage] of ['hostile', 'probing', 'crush', 'possessive', 'pathological', 'sacrifice', 'settled'].entries()) {
    const f = fixture(t, seven.replace("'settled'", "'" + stage + "'"))
    const service = f.boot()
    const row = service.snapshot()
    assert.equal(row.stageLabel, labels[index])
    assert.equal(row.knownDays, 70)
    assert.equal(row.trust, 0.41)
    assert.equal(row.intimacy, 0)
    assert.equal(row.interactions, 89)
    const changed = service.recordExchange('first', 'new', false, f.now(), 8)
    assert.ok(changed.affection > row.affection)
    assert.deepEqual(f.boot().read(), changed)
  }
})

test('旧五阶升级失败可回滚，关闭不迁移，再开后日表写失败也不会半记一次', t => {
  const f = fixture(t, five)
  const before = () => f.db.prepare('SELECT * FROM v_relationship').get()
  const original = before()
  f.boot({ enable: false }).touch()
  assert.deepEqual(before(), original)
  const run = f.store.runSql
  f.store.runSql = function (sql, args) {
    if (sql.startsWith('CREATE VIEW')) throw new Error('模拟升级中断')
    return run.call(this, sql, args)
  }
  const interrupted = new RelationshipService({ store: f.store, settings: completeConfig(), log: { warn() {} } })
  assert.equal(interrupted.ensure(), false)
  interrupted.touch()
  assert.deepEqual(before(), original)
  assert.equal(f.db.prepare("SELECT count(*) n FROM pragma_table_info('relationship') WHERE name='familiarity'").get().n, 0)
  f.store.runSql = run
  const service = f.boot()
  assert.equal(service.snapshot().stageLabel, '相知')
  const preserved = before()
  f.db.exec("CREATE TRIGGER fail_daily BEFORE INSERT ON relationship_daily BEGIN SELECT RAISE(ABORT,'full'); END")
  f.advance()
  service.touch()
  assert.deepEqual(before(), preserved)
  assert.match(f.warnings.join(' '), /full/)
})

test('同日五分钟说完同样六十字，拆分、模型耗时和重启不改变四维，更多表达和持续时间各自有效', t => {
  function play(parts, units = 60, minutes = 5, slow = false) {
    const f = fixture(t, '', new Date(2026, 0, 1, 10).getTime())
    let service = f.boot()
    let elapsed = 0
    for (let i = 0; i < parts; i++) {
      const at = Math.round(i * minutes * 60000 / (parts - 1))
      f.advance(at - elapsed)
      elapsed = at
      if (slow && i === 1) service = f.boot()
      const receivedAt = f.now()
      if (slow) f.advance(25 * 60000)
      const key = String(i)
      const result = service.recordExchange('first', key, false, receivedAt, units / parts)
      assert.deepEqual(service.recordExchange('first', key, false, receivedAt, 999), result)
    }
    return service.read()
  }
  const short = play(3)
  for (const split of [play(6), play(15), play(6, 60, 5, true)]) {
    assert.equal(split.segmentUnits, 60)
    assert.equal(split.segmentActiveMs, 300000)
    for (const key of ['familiarity', 'affection', 'trust', 'intimacy', 'contactDays']) {
      assert.ok(Math.abs(split[key] - short[key]) < 1e-12, key)
    }
  }
  const brief = play(6, 60, 1)
  const little = play(6, 6)
  const longer = play(6, 120)
  assert.ok(brief.intimacy < short.intimacy && little.intimacy < short.intimacy)
  assert.ok(little.familiarity < short.familiarity && short.familiarity < longer.familiarity)
  assert.ok(Math.abs(short.trust - longer.trust) < 1e-12)
})

test('旧档轮数不折算表达量，久等不算长谈，间隔二十分钟重开一段且不发开场奖励', t => {
  const f = fixture(t, five + 'ALTER TABLE relationship ADD COLUMN recent_turns REAL NOT NULL DEFAULT 800;')
  const service = f.boot()
  assert.equal(service.read().segmentUnits, 0)
  const first = service.recordExchange('first', 'initial', false, f.now(), 30)
  f.advance(19 * 60000)
  const next = service.recordExchange('first', 'follow', false, f.now(), 30)
  assert.equal(next.segmentUnits, 60)
  assert.equal(next.segmentActiveMs, 3 * 60000)
  assert.ok(next.intimacy > first.intimacy)
  f.advance(20 * 60000)
  const resumed = f.boot().recordExchange('first', 'back', false, f.now(), 5)
  assert.equal(resumed.segmentUnits, 5)
  assert.equal(resumed.segmentActiveMs, 0)
  assert.ok(resumed.affection > next.affection)
  assert.equal(resumed.trust, next.trust, '同一天重新开聊不再领回访收益')
  const blank = service.recordExchange('first', 'no-text', false, f.now(), 0)
  assert.equal(totalGrowth(resumed, blank), 0)
  assert.equal(f.db.prepare('SELECT recent_turns FROM relationship').get().recent_turns, 800)
})

test('活跃天数按用户的本地日期和角色累计，久别、重启和主动开场不补空白日', t => {
  function returnAfter(days) {
    const f = fixture(t, '', new Date(2026, 0, 5, 9).getTime())
    let service = f.boot()
    const first = service.recordExchange('first', 'hello', false, f.now(), 20)
    assert.equal(first.knownDays, 1)
    assert.equal(first.lastActiveDay, 20260105)
    assert.equal(first.contactDays, 0)
    assert.equal(first.trust, 0.05)
    f.advance(8 * 3600000)
    const later = service.recordExchange('first', 'same-day', false, f.now(), 20)
    assert.equal(later.knownDays, 1)
    assert.equal(later.trust, first.trust)
    assert.ok(later.familiarity > first.familiarity)
    f.advance(days * DAY - 8 * 3600000)
    service.recordProactive(f.now(), 'first')
    const other = service.recordExchange('second', 'back', false, f.now(), 8)
    assert.equal(other.knownDays, 1)
    service = f.boot()
    assert.deepEqual(service.read(), later)
    assert.deepEqual(service.recordExchange('first', 'hello', false, f.now(), 20), later)
    const back = service.recordExchange('first', 'back', true, f.now(), 20)
    assert.equal(back.knownDays, 2)
    assert.equal(back.contactDays, 1)
    assert.ok(back.trust > later.trust)
    assert.equal(f.db.prepare('SELECT known_days FROM v_relationship WHERE persona_id=?').get('first').known_days, 2)
    assert.deepEqual(f.boot().read(), back)
    return [back.trust, back.familiarity, back.affection, back.intimacy]
  }
  const nextDay = returnAfter(1)
  for (const days of [7, 30, 180]) assert.deepEqual(returnAfter(days), nextDay)
})

test('跨午夜按开口日期结算，忽略空表达和重复日期；换日不打断同一段交流', t => {
  const firstAt = new Date(2026, 0, 31, 23, 59).getTime()
  const f = fixture(t, '', firstAt)
  let service = f.boot()
  f.advance(120000)
  const first = service.recordExchange('first', 'late', false, firstAt, 20)
  assert.equal(first.lastActiveDay, 20260131)
  assert.equal(first.knownDays, 1)
  service = f.boot()
  const empty = service.recordExchange('first', 'empty', false, f.now(), 0)
  assert.equal(empty.lastActiveDay, first.lastActiveDay)
  assert.equal(empty.knownDays, 1)
  assert.equal(totalGrowth(first, empty), 0)
  f.advance(60000)
  const second = service.recordExchange('first', 'after', false, f.now(), 20)
  assert.equal(second.lastActiveDay, 20260201)
  assert.equal(second.knownDays, 2)
  assert.equal(second.contactDays, 1)
  assert.equal(second.segmentUnits, 40)
  assert.equal(second.segmentActiveMs, 60000)
  f.advance(-5 * 60000)
  service.recordExchange('first', 'clock-back', false, f.now(), 2)
  f.advance(5 * 60000)
  const back = f.boot().recordExchange('first', 'clock-restored', false, f.now(), 2)
  assert.equal(back.knownDays, 2)
  assert.equal(back.trust, second.trust)
  assert.equal(back.lastActiveDay, second.lastActiveDay)
})

test('旧五阶段保留已显示天数和已折算的信任基础，升级当天不重领，迟到的谈心不算新的一天', t => {
  const f = fixture(t, five + `
    ALTER TABLE relationship ADD COLUMN contact_days REAL NOT NULL DEFAULT 2.5;
    ALTER TABLE relationship ADD COLUMN familiarity REAL;
    UPDATE relationship SET updated_at=${start}, familiarity=0.63;
  `)
  const service = f.boot()
  const before = service.read()
  const today = service.recordExchange('first', 'today', false, f.now(), 20)
  assert.equal(today.knownDays, 48)
  assert.equal(today.contactDays, 2.5)
  assert.equal(today.trust, before.trust)
  assert.equal(today.stage, before.stage)
  f.advance(30 * DAY)
  assert.ok(f.boot().recordHeartTalk('first', ['today']))
  assert.equal(service.read().lastActiveDay, today.lastActiveDay)
  assert.equal(service.read().knownDays, 48)
  const back = service.recordExchange('first', 'return', false, f.now(), 10)
  assert.equal(back.knownDays, 49)
  assert.equal(back.contactDays, 3.5)
  assert.deepEqual(f.boot().read(), back)
})

test('信任的时间收益递增，每天只说晚安也能走完五阶段，越往后需要相处越久', t => {
  const f = fixture(t)
  const service = f.boot()
  const labels = [service.snapshot().stageLabel]
  const reached = [0]
  const trust = []
  for (let day = 1; day <= 365; day++) {
    service.recordExchange('first', 'daily-' + day, false, f.now(), 2)
    const row = service.snapshot()
    trust.push(row.trust)
    if (row.stage > labels.length) {
      assert.equal(row.stage, labels.length + 1)
      labels.push(row.stageLabel)
      reached.push(day)
    }
    f.advance()
  }
  assert.ok(trust[60] - trust[59] > trust[2] - trust[1])
  assert.deepEqual(labels, ['初识', '熟络', '亲近', '相知', '深厚'])
  for (let j = 2; j < reached.length; j++) {
    assert.ok(reached[j] - reached[j - 1] > reached[j - 1] - reached[j - 2], reached.join(','))
  }
  f.db.exec('UPDATE relationship SET trust=0')
  assert.equal(service.touch().stage, 5)
})

test('粘贴长文、密集短聊和久别都不能冒充长期陪伴，增速为零时仍可记录互动', t => {
  const f = fixture(t)
  const service = f.boot()
  const paste = service.recordExchange('second', 'paste', false, f.now(), 100000)
  assert.ok(paste.familiarity < 0.09 && paste.intimacy === 0 && paste.stage === 1)
  for (let i = 0; i < 900; i++) {
    service.recordExchange('first', String(i), false, f.now(), 10)
    f.advance(30000)
  }
  const before = service.read()
  assert.ok(before.familiarity > paste.familiarity && before.intimacy > paste.intimacy && before.stage < 3)
  f.advance(180 * DAY)
  assert.deepEqual(service.read(), before)
  const after = service.touch()
  assert.ok(after.trust > before.trust && after.trust < before.trust + 0.02)
  const frozen = f.boot({ trustPerTurn: 0 }).recordExchange('first', 'paused', false, f.now(), 500)
  for (const key of ['familiarity', 'affection', 'trust', 'intimacy', 'stage']) assert.equal(frozen[key], after[key])
  assert.equal(frozen.interactions, after.interactions + 1)
})

test('每个维度只补充自身的感受，不决定身份或要求特定的说话方式', async () => {
  const { relationshipContext } = await import('../plugin-profile/node_modules/@ondra/cordis-plugin-ondra-relationship/lib/progress.js')
  const absent = { familiarity: 0, affection: 0, trust: 0, intimacy: 0 }
  const fresh = relationshipContext(absent)
  assert.match(fresh, /沿用角色设定.*没约定亲疏时/)
  const contexts = new Set()
  for (const key of Object.keys(absent)) {
    for (const score of [0.31, 0.95]) {
      const text = relationshipContext({ ...absent, [key]: score })
      assert.doesNotMatch(text, /初识|朋友|恋人|亲属|撒娇|称呼|先开口|必须|不能|阶段|\d/)
      contexts.add(text)
    }
  }
  assert.equal(contexts.size, 8)
  const familiar = relationshipContext({ ...absent, familiarity: 0.9 })
  const caring = relationshipContext({ ...absent, affection: 0.9 })
  assert.match(familiar, /有记录的旧事/)
  assert.doesNotMatch(familiar, /挂念|分享顾虑|私人的感受/)
  assert.match(caring, /关心.*后续/)
  assert.doesNotMatch(caring, /熟悉彼此|分享顾虑|私人的感受/)
})

test('同一阶段和同样的聊天次数也能有不同的相处分寸，单一高信任不能升阶', t => {
  const f = fixture(t)
  const service = f.boot()
  service.recordExchange('first', 'A', false, f.now(), 20)
  service.recordExchange('second', 'B', false, f.now(), 20)
  f.advance(5 * 60_000)
  service.recordExchange('first', 'C', false, f.now(), 20)
  f.advance(45 * 60_000)
  service.recordExchange('second', 'D', false, f.now(), 20)
  const a = service.read()
  f.switchTo('second')
  const b = service.read()
  assert.equal(a.stage, b.stage)
  assert.equal(a.segmentUnits, 40)
  assert.equal(b.segmentUnits, 20)
  assert.ok(a.familiarity > b.familiarity)
  assert.ok(b.affection > a.affection)
  assert.ok(a.intimacy > b.intimacy)
  f.db.exec("UPDATE relationship SET trust=1, affection=0.7, familiarity=0.7, intimacy=0.5 WHERE persona_id='first'")
  f.db.exec("UPDATE relationship SET trust=1 WHERE persona_id='second'")
  assert.notEqual(service.context('first'), service.context('second'))
  assert.doesNotMatch(service.context('first'), /初识|熟络|亲近|相知|深厚|\d/)
  f.advance(12 * DAY)
  assert.equal(service.touch().stage, 1)
  f.switchTo('first')
  assert.equal(service.touch().stage, 2, '旧档即使已有高读数，单次互动也至多升一个阶段')
  assert.equal(f.boot({ enable: false }).context('first'), '')
})

test('主动开场只记原角色的额度，跨日仍有冷却，接话才增长且重放不重复', t => {
  const f = fixture(t, five)
  const service = f.boot()
  f.advance(2 * DAY - 60000)
  const at = start + 2 * DAY - 60000
  assert.equal(service.checkProactive().ok, true)
  const original = service.read()
  f.switchTo('second')
  service.recordProactive(at, 'first')
  service.recordProactive(at, 'first')
  assert.equal(service.readDaily(service.peerId, '2026-01-02').proactiveUsed, 0)
  f.switchTo('first')
  assert.deepEqual(service.read(), original)
  assert.equal(service.readDaily(service.peerId, '2026-01-02').proactiveUsed, 1)
  f.advance(120000)
  assert.equal(service.checkProactive().reason, '冷却中')
  const replied = service.recordExchange('first', 'reply-1', true, f.now(), 7)
  assert.ok(replied.affection > original.affection)
  assert.ok(replied.familiarity > original.familiarity)
  assert.equal(replied.segmentActiveMs, 0)
  const normal = fixture(t, five)
  normal.advance(f.now() - normal.now())
  const unprompted = normal.boot().recordExchange('first', 'reply-1', false, normal.now(), 7)
  assert.deepEqual(replied, unprompted, '同一天用户自己开口或回复主动分享，回访收益相同')
  assert.equal(replied.interactions, original.interactions + 1)
  assert.deepEqual(f.boot().recordExchange('first', 'reply-1'), replied)
})

const totalGrowth = (before, after) => ['familiarity', 'affection', 'trust', 'intimacy']
  .reduce((sum, name) => sum + (after[name] - before[name]), 0)

test('谈心异步补给原角色，首段按剩余空间加分，跨日重放、重叠和缺失回执都不多记', t => {
  const f = fixture(t, five)
  let service = f.boot()
  service.recordExchange('first', 'a', false, f.now(), 20)
  f.advance(60000)
  const original = service.recordExchange('first', 'b', false, f.now(), 12)
  f.switchTo('second')
  const second = service.recordExchange('second', 'c')
  f.advance(2 * DAY)
  service = f.boot()
  assert.equal(service.recordHeartTalk('second', ['a', 'b']), false)
  assert.equal(service.recordHeartTalk('first', ['a', 'c']), false)
  assert.equal(service.recordHeartTalk('first', ['a', 'a', 'b']), true)
  assert.deepEqual(service.read(), second)
  f.switchTo('first')
  const bonus = service.read()
  assert.equal(bonus.heartTalks, 1)
  for (const [key, ratio] of Object.entries({ affection: 0.02, trust: 0.05, intimacy: 0.10 })) {
    assert.ok(Math.abs((bonus[key] - original[key]) / (1 - original[key]) - ratio) < 1e-10)
  }
  for (const key of ['familiarity', 'interactions', 'contactDays', 'segmentUnits', 'segmentActiveMs', 'updatedAt']) {
    assert.equal(bonus[key], original[key])
  }
  assert.equal(service.recordHeartTalk('first', ['b']), false)
  assert.deepEqual(f.boot().recordExchange('first', 'a'), bonus)
  assert.equal(f.boot().recordHeartTalk('first', ['a', 'b']), false)
  assert.deepEqual(service.read(), bonus)
})

test('同日多段谈心奖励递减，每段四维总增量至少是原段的四倍，重启不重置次数', t => {
  const f = fixture(t)
  let service = f.boot()
  let last = Infinity
  for (let j = 0; j < 120; j++) {
    if (j === 5) service = f.boot()
    const before = service.read()
    const keys = ['open-' + j, 'follow-' + j]
    for (const key of keys) {
      f.advance(60000)
      service.recordExchange('first', key, false, f.now(), 10)
    }
    const ordinary = service.read()
    assert.equal(service.recordHeartTalk('first', keys), true)
    const after = service.read()
    const earned = totalGrowth(ordinary, after)
    const base = totalGrowth(before, ordinary)
    assert.ok(earned > 0 && totalGrowth(before, after) + 1e-12 >= 4 * base, '第 ' + (j + 1) + ' 段')
    assert.ok(earned <= last + 1e-12)
    last = earned
    assert.equal(after.heartTalks, j + 1)
    assert.equal(after.interactions, (j + 1) * 2)
  }
  const before = service.read()
  const keys = []
  f.advance(6 * 60 * 60000)
  for (let j = 0; j < 8; j++) {
    keys.push('late-' + j)
    f.advance(60000)
    service.recordExchange('first', keys.at(-1), false, f.now(), 20)
  }
  const complete = service.read()
  f.advance(DAY)
  const later = service.recordExchange('first', 'ordinary-later', false, f.now(), 2)
  assert.equal(f.boot().recordHeartTalk('first', keys), true)
  const base = totalGrowth(before, complete)
  const bonus = totalGrowth(later, service.read())
  assert.notEqual(base, totalGrowth(complete, later), '延迟提炼时需区分原段和后来聊天的收益')
  assert.ok(Math.abs(bonus - 3 * base) < 1e-12, '已结算的普通收益只补三份，合计四倍')
  const saved = f.db.prepare("SELECT SUM(bonus_gain) AS bonus FROM relationship_exchange WHERE key LIKE '%late-%'").get()
  assert.ok(Math.abs(saved.bonus - bonus) < 1e-12, '多条交流合为一段，补分只记一次')
})

test('补分与回执同一事务，写入失败能重试；禁用期间的互动不会被事后补算', t => {
  const f = fixture(t)
  const service = f.boot()
  const before = service.recordExchange('first', 'one', false, f.now(), 25)
  f.db.exec("CREATE TRIGGER busy BEFORE UPDATE ON relationship_exchange BEGIN SELECT RAISE(ABORT,'busy'); END")
  assert.equal(service.recordHeartTalk('first', ['one']), false)
  assert.deepEqual(service.read(), before)
  f.db.exec('DROP TRIGGER busy')
  assert.equal(service.recordHeartTalk('first', ['one']), true)
  const frozen = f.boot({ trustPerTurn: 0 })
  frozen.recordExchange('first', 'frozen')
  assert.equal(frozen.recordHeartTalk('first', ['frozen']), false)
  assert.equal(f.boot().recordHeartTalk('first', ['frozen']), false)
  assert.equal(f.boot({ enable: false }).recordHeartTalk('first', ['one']), false)
})
