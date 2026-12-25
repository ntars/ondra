export const RELATIONSHIP_SERVICE_KEY = 'ondra-relationship'
export const CONFIG_SECTION_ID = 'relationship'
export const TABLE_RELATIONSHIP = 'relationship'
export const TABLE_RELATIONSHIP_DAILY = 'relationship_daily'
export const TABLE_EXCHANGE = 'relationship_exchange'
export const TABLE_PROMISE_RECEIPT = 'relationship_promise'
export const DEFAULT_PEER = 'owner'
export const DAY_MS = 86_400_000

/** 阶段只记录长期里程碑。界面从视图读中文名，模型只看本轮相处线索。 */
export const STAGE_ZH: Readonly<Record<number, string>> = Object.freeze({
  1: '初识',
  2: '熟络',
  3: '亲近',
  4: '相知',
  5: '深厚',
})
export const STAGE_MAX = Object.keys(STAGE_ZH).length

export interface Dimensions {
  familiarity: number
  affection: number
  trust: number
  intimacy: number
}

export interface RelationRow extends Dimensions {
  peerId: string
  personaId: string
  interactions: number
  /** 信任曲线累计的回访天数。保留旧版已经结算的小数，首次见面不加回访。 */
  contactDays: number
  /** 最近有用户交流的本地日期 YYYYMMDD，0 表示尚无记录。 */
  lastActiveDay: number
  /** 本段累计的用户表达量与接话间隔。只存数字，跨午夜及重启可续算。 */
  segmentUnits: number
  segmentActiveMs: number
  heartTalks: number
  stage: number
  /** 面板累积值。新档从第一次有效交流当天起计一日。 */
  knownDays: number
  stageSince: number
  firstSeenAt: number
  updatedAt: number
}

export interface DailyRow {
  key: string
  peerId: string
  day: string
  trustGain: number
  proactiveUsed: number
  lastProactiveAt: number
  lastSpokeAt: number
  lastReplyKey: string
  updatedAt: number
}

export function dailyKeyOf(peer: string, day: string): string {
  return peer + '|' + day
}

export function utcDayOf(at: number): string {
  return new Date(at).toISOString().slice(0, 10)
}

/** 只比较日期先后，避免用 24 小时的倍数推算本地日期。 */
export function localDayOf(at: number): number {
  const date = new Date(at)
  return date.getFullYear() * 10000 + (date.getMonth() + 1) * 100 + date.getDate()
}

export const RELATIONSHIP_TABLE = Object.freeze({
  name: TABLE_RELATIONSHIP,
  columns: Object.freeze([
    Object.freeze({ name: 'peer_id', type: 'TEXT', notNull: true, primaryKey: true }),
    Object.freeze({ name: 'trust', type: 'REAL', notNull: true, default: '0.05' }),
    // Null distinguishes a pre-upgrade row from an explicit zero.
    Object.freeze({ name: 'familiarity', type: 'REAL' }),
    Object.freeze({ name: 'affection', type: 'REAL' }),
    Object.freeze({ name: 'intimacy', type: 'REAL' }),
    Object.freeze({ name: 'interactions', type: 'INTEGER', notNull: true, default: '0' }),
    Object.freeze({ name: 'contact_days', type: 'REAL', notNull: true, default: '0' }),
    Object.freeze({ name: 'last_active_day', type: 'INTEGER' }),
    Object.freeze({ name: 'segment_units', type: 'INTEGER', notNull: true, default: '0' }),
    Object.freeze({ name: 'segment_active_ms', type: 'INTEGER', notNull: true, default: '0' }),
    Object.freeze({ name: 'heart_talks', type: 'INTEGER', notNull: true, default: '0' }),
    Object.freeze({ name: 'persona_id', type: 'TEXT', notNull: true, default: "''" }),
    Object.freeze({ name: 'stage', type: 'INTEGER', notNull: true, default: '1' }),
    Object.freeze({ name: 'known_days', type: 'INTEGER', notNull: true, default: '0' }),
    Object.freeze({ name: 'stage_since', type: 'INTEGER', notNull: true, default: '0' }),
    Object.freeze({ name: 'first_seen_at', type: 'INTEGER', notNull: true, default: '0' }),
    Object.freeze({ name: 'updated_at', type: 'INTEGER', notNull: true, default: '0' }),
  ]),
  strict: true,
})
/** 消息编号与增量随普通互动写入。补奖只改 bonus_gain，不重复保存原话。 */
export const EXCHANGE_TABLE = Object.freeze({
  name: TABLE_EXCHANGE,
  columns: Object.freeze([
    Object.freeze({ name: 'key', type: 'TEXT', notNull: true, primaryKey: true }),
    Object.freeze({ name: 'base_gain', type: 'REAL', notNull: true }),
    Object.freeze({ name: 'bonus_gain', type: 'REAL' }),
  ]),
  strict: true,
})

/** 只记结算结果，原话与责任方留在承诺库。按确认消息的本地日期独立计奖。 */
export const PROMISE_RECEIPT_TABLE = Object.freeze({
  name: TABLE_PROMISE_RECEIPT,
  columns: Object.freeze([
    { name: 'key', type: 'TEXT', notNull: true, primaryKey: true },
    { name: 'peer_id', type: 'TEXT', notNull: true },
    { name: 'day', type: 'INTEGER', notNull: true },
    { name: 'outcome', type: 'TEXT', notNull: true },
    { name: 'delta', type: 'REAL', notNull: true },
  ]),
  indexes: [{ name: 'idx_relationship_promise_day', columns: ['peer_id', 'day', 'outcome'] }],
  strict: true,
})

/** UTC 只用于主动额度。trust_gain 沿用旧列记录当日变化，不限制成长。 */
export const RELATIONSHIP_DAILY_TABLE = Object.freeze({
  name: TABLE_RELATIONSHIP_DAILY,
  columns: Object.freeze([
    Object.freeze({ name: 'key', type: 'TEXT', notNull: true, primaryKey: true }),
    Object.freeze({ name: 'peer_id', type: 'TEXT', notNull: true }),
    Object.freeze({ name: 'day', type: 'TEXT', notNull: true }),
    Object.freeze({ name: 'trust_gain', type: 'REAL', notNull: true, default: '0' }),
    Object.freeze({ name: 'proactive_used', type: 'INTEGER', notNull: true, default: '0' }),
    Object.freeze({ name: 'last_proactive_at', type: 'INTEGER', notNull: true, default: '0' }),
    Object.freeze({ name: 'last_spoke_at', type: 'INTEGER', notNull: true, default: '0' }),
    Object.freeze({ name: 'last_reply_key', type: 'TEXT', notNull: true, default: "''" }),
    Object.freeze({ name: 'updated_at', type: 'INTEGER', notNull: true, default: '0' }),
  ]),
  strict: true,
})
