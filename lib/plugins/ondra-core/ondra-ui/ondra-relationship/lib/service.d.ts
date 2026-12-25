import { type DailyRow, type RelationRow } from './types.js';
import { type StorePort } from './storage.js';
import type { ConfigShape } from './settings.js';
export { DEFAULT_PEER, type RelationRow } from './types.js';
export interface ServiceDeps {
    store?: StorePort;
    log: {
        info(...args: unknown[]): void;
        warn(...args: unknown[]): void;
    };
    settings: ConfigShape;
    now?: () => number;
    activePersona?: () => string | undefined;
}
declare const promiseTrust: {
    readonly kept: 0.02;
    readonly minor: 0;
    readonly moderate: -0.02;
    readonly severe: -0.05;
};
type PromiseResult = {
    personaId: string;
    promiseId: string;
    replyKey: string;
    at: number;
    party: 'user' | 'shared';
    outcome: keyof typeof promiseTrust;
};
export declare class RelationshipService {
    private readonly deps;
    private db?;
    private readonly rows;
    private readonly days;
    private readonly receipts;
    private ownerPersona?;
    constructor(deps: ServiceDeps);
    private now;
    ensure(): boolean;
    /** 旧存档没有角色标识。首次激活的角色认领 owner 原行及其日额，其余角色单独记。 */
    private peerFor;
    get peerId(): string;
    private fetch;
    read(peer?: string): RelationRow;
    readDaily(peer: string, day: string): DailyRow;
    private writeDaily;
    private writeRelation;
    private receipt;
    private writeReceipt;
    /** 日额、去重号、关系在同一事务提交。读取失败时绝不用默认数值覆盖存档。 */
    touch(peer?: string, replyKey?: string, repliedToShare?: boolean, receivedAt?: number, expressionUnits?: number): RelationRow;
    recordExchange(personaId: string, replyKey: string, repliedToShare?: boolean, receivedAt?: number, expressionUnits?: number): RelationRow | undefined;
    get acceptsHeartTalks(): boolean;
    /** 仅对已完成、同角色、尚未结算的原轮次补奖。提炼可能跨日、跨重启或晚于切换角色。 */
    recordHeartTalk(personaId: string, replyKeys: readonly string[]): boolean;
    /** 承诺库在同一 SQLite 事务内复查并关闭原件。写入失败向上抛，整批仍可安全重试。 */
    recordPromise(event: PromiseResult, close: () => boolean): boolean;
    stage(peer?: string): number;
    snapshot(peer?: string): Readonly<{
        stageLabel: string;
        peerId: string;
        personaId: string;
        interactions: number;
        contactDays: number;
        lastActiveDay: number;
        segmentUnits: number;
        segmentActiveMs: number;
        heartTalks: number;
        stage: number;
        knownDays: number;
        stageSince: number;
        firstSeenAt: number;
        updatedAt: number;
        familiarity: number;
        affection: number;
        trust: number;
        intimacy: number;
    }>;
    /** 普通对话和主动开场传入本轮角色。临时提示不进入人格前缀或会话历史。 */
    context(personaId: string): string;
    /** 发起与送达都复查。只看熟悉程度、冷却和额度，不把阶段当作权限。 */
    checkProactive(now?: number, personaId?: string | undefined): {
        ok: boolean;
        reason: string;
    };
    /** 兼容先预留再确认的调用方。桌面仅在送达后调用 recordProactive。 */
    mayProactive(now?: number): {
        ok: boolean;
        reason: string;
    } | {
        reserved: boolean;
        used: number;
        cap: number;
        ok: boolean;
        reason: string;
    };
    recordProactive(now?: number, personaId?: string | undefined): void;
    confirmProactive(_messageId: string, now?: number): {
        ok: boolean;
        used: number;
    };
    releaseProactive(reason: string, now?: number): {
        ok: boolean;
        used: number;
    };
    silence(now?: number): number;
    get availableNow(): boolean;
    get serviceKey(): string;
}
