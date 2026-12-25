export declare const RELATIONSHIP_SERVICE_KEY = "ondra-relationship";
export declare const CONFIG_SECTION_ID = "relationship";
export declare const TABLE_RELATIONSHIP = "relationship";
export declare const TABLE_RELATIONSHIP_DAILY = "relationship_daily";
export declare const TABLE_EXCHANGE = "relationship_exchange";
export declare const TABLE_PROMISE_RECEIPT = "relationship_promise";
export declare const DEFAULT_PEER = "owner";
export declare const DAY_MS = 86400000;
/** 阶段只记录长期里程碑。界面从视图读中文名，模型只看本轮相处线索。 */
export declare const STAGE_ZH: Readonly<Record<number, string>>;
export declare const STAGE_MAX: number;
export interface Dimensions {
    familiarity: number;
    affection: number;
    trust: number;
    intimacy: number;
}
export interface RelationRow extends Dimensions {
    peerId: string;
    personaId: string;
    interactions: number;
    /** 信任曲线累计的回访天数。保留旧版已经结算的小数，首次见面不加回访。 */
    contactDays: number;
    /** 最近有用户交流的本地日期 YYYYMMDD，0 表示尚无记录。 */
    lastActiveDay: number;
    /** 本段累计的用户表达量与接话间隔。只存数字，跨午夜及重启可续算。 */
    segmentUnits: number;
    segmentActiveMs: number;
    heartTalks: number;
    stage: number;
    /** 面板累积值。新档从第一次有效交流当天起计一日。 */
    knownDays: number;
    stageSince: number;
    firstSeenAt: number;
    updatedAt: number;
}
export interface DailyRow {
    key: string;
    peerId: string;
    day: string;
    trustGain: number;
    proactiveUsed: number;
    lastProactiveAt: number;
    lastSpokeAt: number;
    lastReplyKey: string;
    updatedAt: number;
}
export declare function dailyKeyOf(peer: string, day: string): string;
export declare function utcDayOf(at: number): string;
/** 只比较日期先后，避免用 24 小时的倍数推算本地日期。 */
export declare function localDayOf(at: number): number;
export declare const RELATIONSHIP_TABLE: Readonly<{
    name: "relationship";
    columns: readonly (Readonly<{
        name: "peer_id";
        type: "TEXT";
        notNull: true;
        primaryKey: true;
    }> | Readonly<{
        name: "trust";
        type: "REAL";
        notNull: true;
        default: "0.05";
    }> | Readonly<{
        name: "familiarity";
        type: "REAL";
    }> | Readonly<{
        name: "affection";
        type: "REAL";
    }> | Readonly<{
        name: "intimacy";
        type: "REAL";
    }> | Readonly<{
        name: "interactions";
        type: "INTEGER";
        notNull: true;
        default: "0";
    }> | Readonly<{
        name: "contact_days";
        type: "REAL";
        notNull: true;
        default: "0";
    }> | Readonly<{
        name: "last_active_day";
        type: "INTEGER";
    }> | Readonly<{
        name: "segment_units";
        type: "INTEGER";
        notNull: true;
        default: "0";
    }> | Readonly<{
        name: "segment_active_ms";
        type: "INTEGER";
        notNull: true;
        default: "0";
    }> | Readonly<{
        name: "heart_talks";
        type: "INTEGER";
        notNull: true;
        default: "0";
    }> | Readonly<{
        name: "persona_id";
        type: "TEXT";
        notNull: true;
        default: "''";
    }> | Readonly<{
        name: "stage";
        type: "INTEGER";
        notNull: true;
        default: "1";
    }> | Readonly<{
        name: "known_days";
        type: "INTEGER";
        notNull: true;
        default: "0";
    }> | Readonly<{
        name: "stage_since";
        type: "INTEGER";
        notNull: true;
        default: "0";
    }> | Readonly<{
        name: "first_seen_at";
        type: "INTEGER";
        notNull: true;
        default: "0";
    }> | Readonly<{
        name: "updated_at";
        type: "INTEGER";
        notNull: true;
        default: "0";
    }>)[];
    strict: true;
}>;
/** 消息编号与增量随普通互动写入。补奖只改 bonus_gain，不重复保存原话。 */
export declare const EXCHANGE_TABLE: Readonly<{
    name: "relationship_exchange";
    columns: readonly (Readonly<{
        name: "key";
        type: "TEXT";
        notNull: true;
        primaryKey: true;
    }> | Readonly<{
        name: "base_gain";
        type: "REAL";
        notNull: true;
    }> | Readonly<{
        name: "bonus_gain";
        type: "REAL";
    }>)[];
    strict: true;
}>;
/** 只记结算结果，原话与责任方留在承诺库。按确认消息的本地日期独立计奖。 */
export declare const PROMISE_RECEIPT_TABLE: Readonly<{
    name: "relationship_promise";
    columns: readonly ({
        name: string;
        type: string;
        notNull: boolean;
        primaryKey: boolean;
    } | {
        name: string;
        type: string;
        notNull: boolean;
        primaryKey?: undefined;
    })[];
    indexes: {
        name: string;
        columns: string[];
    }[];
    strict: true;
}>;
/** UTC 只用于主动额度。trust_gain 沿用旧列记录当日变化，不限制成长。 */
export declare const RELATIONSHIP_DAILY_TABLE: Readonly<{
    name: "relationship_daily";
    columns: readonly (Readonly<{
        name: "key";
        type: "TEXT";
        notNull: true;
        primaryKey: true;
    }> | Readonly<{
        name: "peer_id";
        type: "TEXT";
        notNull: true;
    }> | Readonly<{
        name: "day";
        type: "TEXT";
        notNull: true;
    }> | Readonly<{
        name: "trust_gain";
        type: "REAL";
        notNull: true;
        default: "0";
    }> | Readonly<{
        name: "proactive_used";
        type: "INTEGER";
        notNull: true;
        default: "0";
    }> | Readonly<{
        name: "last_proactive_at";
        type: "INTEGER";
        notNull: true;
        default: "0";
    }> | Readonly<{
        name: "last_spoke_at";
        type: "INTEGER";
        notNull: true;
        default: "0";
    }> | Readonly<{
        name: "last_reply_key";
        type: "TEXT";
        notNull: true;
        default: "''";
    }> | Readonly<{
        name: "updated_at";
        type: "INTEGER";
        notNull: true;
        default: "0";
    }>)[];
    strict: true;
}>;
