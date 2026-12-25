import { DAY_MS, DEFAULT_PEER, EXCHANGE_TABLE, TABLE_EXCHANGE, RELATIONSHIP_SERVICE_KEY, RELATIONSHIP_TABLE, RELATIONSHIP_DAILY_TABLE, STAGE_ZH, TABLE_RELATIONSHIP, TABLE_RELATIONSHIP_DAILY, dailyKeyOf, utcDayOf, TABLE_PROMISE_RECEIPT, PROMISE_RECEIPT_TABLE, localDayOf, } from './types.js';
import { advance, growth, milestone, relationshipContext, PROACTIVE_FAMILIARITY, rewardHeartTalk, unit } from './progress.js';
import { count, decode, encode, importLegacy, RELATIONSHIP_VIEW, selectRow, } from './storage.js';
export { DEFAULT_PEER } from './types.js';
const promiseTrust = { kept: 0.02, minor: 0, moderate: -0.02, severe: -0.05 };
export class RelationshipService {
    deps;
    db;
    rows = new Map();
    days = new Map();
    receipts = new Map();
    ownerPersona;
    constructor(deps) {
        this.deps = deps;
    }
    now() {
        return this.deps.now?.() ?? Date.now();
    }
    ensure() {
        const store = this.deps.store;
        if (!store || !this.deps.settings.enable)
            return false;
        try {
            const prepare = () => {
                for (const spec of [RELATIONSHIP_TABLE, RELATIONSHIP_DAILY_TABLE, EXCHANGE_TABLE, PROMISE_RECEIPT_TABLE]) {
                    for (const issue of store.ensureTable(spec).issues ?? []) {
                        this.deps.log.warn('关系表 %s：%s', issue.code, issue.detail);
                    }
                }
                importLegacy(store, this.now());
                const owner = selectRow(store, TABLE_RELATIONSHIP, 'peer_id', DEFAULT_PEER);
                this.ownerPersona = owner ? String(owner.persona_id ?? '') : undefined;
                store.runSql('DROP VIEW IF EXISTS v_relationship', []);
                store.runSql(RELATIONSHIP_VIEW, []);
            };
            if (store.transaction)
                store.transaction(prepare);
            else
                prepare();
            this.db = store;
            return true;
        }
        catch (error) {
            this.deps.log.warn('关系存档未就绪，本次只用内存：%s', String(error));
            return false;
        }
    }
    /** 旧存档没有角色标识。首次激活的角色认领 owner 原行及其日额，其余角色单独记。 */
    peerFor(id) {
        if (!id)
            return DEFAULT_PEER;
        if (this.ownerPersona === '' && this.db && this.deps.settings.enable) {
            // 只认领未绑定的旧行。多个内核同时启动时，以事务中重新读到的值为准。
            const store = this.db;
            const bind = () => {
                const owner = selectRow(store, TABLE_RELATIONSHIP, 'peer_id', DEFAULT_PEER);
                if (!owner)
                    return undefined;
                if (owner.persona_id)
                    return String(owner.persona_id);
                store.upsert(TABLE_RELATIONSHIP, { peer_id: DEFAULT_PEER, persona_id: id });
                return id;
            };
            this.ownerPersona = store.transaction ? store.transaction(bind) : bind();
        }
        return this.ownerPersona === id ? DEFAULT_PEER : 'owner:' + id;
    }
    get peerId() { return this.peerFor(this.deps.activePersona?.()); }
    fetch(peer, at) {
        if (!this.db)
            return this.rows.get(peer) ?? decode(peer, {}, at);
        return decode(peer, selectRow(this.db, TABLE_RELATIONSHIP, 'peer_id', peer) ?? {}, at);
    }
    read(peer = this.peerId) {
        try {
            return this.fetch(peer, this.now());
        }
        catch (error) {
            this.deps.log.warn('本次未读到关系：%s', String(error));
            return decode(peer, {}, this.now());
        }
    }
    readDaily(peer, day) {
        const key = dailyKeyOf(peer, day);
        const cached = this.days.get(key);
        if (!this.db && cached)
            return cached;
        const row = this.db ? selectRow(this.db, TABLE_RELATIONSHIP_DAILY, 'key', key) : undefined;
        return {
            key, peerId: peer, day,
            trustGain: Math.max(0, Number(row?.trust_gain ?? 0)),
            proactiveUsed: count(row?.proactive_used),
            lastProactiveAt: count(row?.last_proactive_at),
            lastSpokeAt: count(row?.last_spoke_at),
            lastReplyKey: String(row?.last_reply_key ?? ''),
            updatedAt: count(row?.updated_at),
        };
    }
    writeDaily(row) {
        if (!this.db) {
            this.days.set(row.key, row);
            return;
        }
        this.db.upsert(TABLE_RELATIONSHIP_DAILY, {
            key: row.key,
            peer_id: row.peerId,
            day: row.day,
            trust_gain: row.trustGain,
            proactive_used: row.proactiveUsed,
            last_proactive_at: row.lastProactiveAt,
            last_spoke_at: row.lastSpokeAt,
            last_reply_key: row.lastReplyKey,
            updated_at: row.updatedAt,
        });
    }
    writeRelation(row) {
        if (this.db)
            this.db.upsert(TABLE_RELATIONSHIP, encode(row));
        else
            this.rows.set(row.peerId, row);
    }
    receipt(key) {
        if (!this.db)
            return this.receipts.get(key);
        const entry = selectRow(this.db, TABLE_EXCHANGE, 'key', key);
        if (!entry)
            return undefined;
        const base = Number(entry.base_gain);
        if (!Number.isFinite(base) || base < 0 || base > 4)
            throw new Error('互动增量无效');
        return { key, base_gain: base, bonus_gain: entry.bonus_gain == null ? null : Number(entry.bonus_gain) };
    }
    writeReceipt(entry) {
        if (this.db)
            this.db.upsert(TABLE_EXCHANGE, entry);
        else
            this.receipts.set(entry.key, entry);
    }
    /** 日额、去重号、关系在同一事务提交。读取失败时绝不用默认数值覆盖存档。 */
    touch(peer = this.peerId, replyKey, repliedToShare = false, receivedAt, expressionUnits) {
        if (!this.deps.settings.enable)
            return this.read(peer);
        const at = this.now();
        const write = () => {
            const row = this.fetch(peer, at);
            const daily = this.readDaily(peer, utcDayOf(at));
            const key = replyKey && JSON.stringify([peer, replyKey]);
            if (key && (daily.lastReplyKey === replyKey || this.receipt(key)))
                return row;
            const next = advance(row, at, this.deps.settings.trustPerTurn, repliedToShare, receivedAt, expressionUnits);
            if (peer.startsWith('owner:'))
                next.personaId = peer.slice('owner:'.length);
            this.writeRelation(next);
            if (key)
                this.writeReceipt({ key, base_gain: growth(row, next), bonus_gain: this.acceptsHeartTalks ? null : 0 });
            this.writeDaily({
                ...daily,
                trustGain: daily.trustGain + (next.trust - row.trust),
                lastSpokeAt: at,
                lastReplyKey: replyKey || daily.lastReplyKey,
                updatedAt: at,
            });
            return next;
        };
        try {
            return this.db?.transaction ? this.db.transaction(write) : write();
        }
        catch (error) {
            this.deps.log.warn('本轮关系未提交：%s', String(error));
            return this.read(peer);
        }
    }
    recordExchange(personaId, replyKey, repliedToShare = false, receivedAt, expressionUnits) {
        if (!this.deps.settings.enable || !personaId || !replyKey)
            return;
        return this.touch(this.peerFor(personaId), replyKey, repliedToShare, receivedAt, expressionUnits);
    }
    get acceptsHeartTalks() {
        return this.deps.settings.enable && this.deps.settings.trustPerTurn > 0;
    }
    /** 仅对已完成、同角色、尚未结算的原轮次补奖。提炼可能跨日、跨重启或晚于切换角色。 */
    recordHeartTalk(personaId, replyKeys) {
        if (!this.acceptsHeartTalks || !personaId || !replyKeys.length)
            return false;
        const write = () => {
            const peer = this.peerFor(personaId);
            const receipts = [];
            let ordinary = 0;
            for (const reply of new Set(replyKeys)) {
                if (!reply)
                    return false;
                const entry = this.receipt(JSON.stringify([peer, reply]));
                if (!entry || entry.bonus_gain !== null)
                    return false;
                receipts.push(entry);
                ordinary += entry.base_gain;
            }
            const at = this.now();
            const row = this.fetch(peer, at);
            if (!row.interactions || row.personaId !== personaId)
                return false;
            const { next, bonus } = rewardHeartTalk(row, ordinary, at);
            this.writeRelation(next);
            // 总奖励记在这一段的首轮。其余只标已处理，重试和部分重叠都不会二次发放。
            for (const entry of receipts)
                this.writeReceipt({ ...entry, bonus_gain: entry === receipts[0] ? bonus : 0 });
            return true;
        };
        try {
            return this.db?.transaction ? this.db.transaction(write) : write();
        }
        catch (error) {
            this.deps.log.warn('谈心进展未提交：%s', String(error));
            return false;
        }
    }
    /** 承诺库在同一 SQLite 事务内复查并关闭原件。写入失败向上抛，整批仍可安全重试。 */
    recordPromise(event, close) {
        const db = this.db;
        const { personaId, promiseId, replyKey, at, party, outcome } = event;
        if (!this.deps.settings.enable || !db?.transaction || !personaId || !promiseId || !replyKey ||
            (party !== 'user' && party !== 'shared') || !Object.hasOwn(promiseTrust, outcome) ||
            !Number.isFinite(at) || at <= 0)
            return false;
        const peer = this.peerFor(personaId);
        const key = JSON.stringify([peer, promiseId]);
        const day = localDayOf(at);
        return db.transaction(() => {
            if (selectRow(db, TABLE_PROMISE_RECEIPT, 'key', key) ||
                !this.receipt(JSON.stringify([peer, replyKey])))
                return false;
            const row = this.fetch(peer, at);
            if (!row.interactions || row.personaId !== personaId || !close())
                return false;
            const capped = outcome === 'kept' && db.select(TABLE_PROMISE_RECEIPT, {
                where: [
                    { column: 'peer_id', op: 'eq', value: peer },
                    { column: 'day', op: 'eq', value: day },
                    { column: 'outcome', op: 'eq', value: 'kept' },
                ], limit: 3,
            }).length >= 3;
            const trust = capped || !this.deps.settings.trustPerTurn ? row.trust : unit(row.trust + promiseTrust[outcome]);
            if (trust !== row.trust) {
                const next = { ...row, trust };
                this.writeRelation(trust > row.trust ? milestone(next, Math.max(row.updatedAt, at)) : next);
            }
            db.upsert(TABLE_PROMISE_RECEIPT, { key, peer_id: peer, day, outcome, delta: trust - row.trust });
            return true;
        });
    }
    stage(peer = this.peerId) {
        return this.read(peer).stage;
    }
    snapshot(peer = this.peerId) {
        const row = this.read(peer);
        return Object.freeze({ ...row, stageLabel: STAGE_ZH[row.stage] });
    }
    /** 普通对话和主动开场传入本轮角色。临时提示不进入人格前缀或会话历史。 */
    context(personaId) {
        if (!this.deps.settings.enable || !personaId)
            return '';
        try {
            return relationshipContext(this.fetch(this.peerFor(personaId), this.now()));
        }
        catch (error) {
            this.deps.log.warn('本轮未能读取相处分寸：%s', String(error));
            return '';
        }
    }
    /** 发起与送达都复查。只看熟悉程度、冷却和额度，不把阶段当作权限。 */
    checkProactive(now = this.now(), personaId = this.deps.activePersona?.()) {
        const { enable, cooldownMinutes, proactiveDailyCap } = this.deps.settings;
        if (!enable)
            return { ok: false, reason: '已关闭' };
        try {
            const peer = this.peerFor(personaId);
            if (this.fetch(peer, now).familiarity < PROACTIVE_FAMILIARITY) {
                return { ok: false, reason: '还不熟' };
            }
            const daily = this.readDaily(peer, utcDayOf(now));
            // 额度在 UTC 换日时重置，冷却按实际间隔计算（配置上限为一天）。
            const lastSpoke = daily.lastSpokeAt || this.readDaily(peer, utcDayOf(now - DAY_MS)).lastSpokeAt;
            if (lastSpoke > 0 && now - lastSpoke < cooldownMinutes * 60_000) {
                return { ok: false, reason: '冷却中' };
            }
            if (daily.proactiveUsed >= proactiveDailyCap)
                return { ok: false, reason: '今日额度用完' };
            return { ok: true, reason: 'ok' };
        }
        catch (error) {
            this.deps.log.warn('未能核实主动额度：%s', String(error));
            return { ok: false, reason: '额度不可用' };
        }
    }
    /** 兼容先预留再确认的调用方。桌面仅在送达后调用 recordProactive。 */
    mayProactive(now = this.now()) {
        const check = this.checkProactive(now);
        if (!check.ok)
            return check;
        const daily = this.readDaily(this.peerId, utcDayOf(now));
        this.writeDaily({ ...daily, proactiveUsed: daily.proactiveUsed + 1, lastSpokeAt: now, updatedAt: now });
        return { ...check, reserved: true, used: daily.proactiveUsed + 1, cap: this.deps.settings.proactiveDailyCap };
    }
    recordProactive(now = this.now(), personaId = this.deps.activePersona?.()) {
        if (!this.deps.settings.enable)
            return;
        const daily = this.readDaily(this.peerFor(personaId), utcDayOf(now));
        if (daily.lastProactiveAt >= now)
            return;
        this.writeDaily({
            ...daily,
            proactiveUsed: daily.proactiveUsed + 1,
            lastProactiveAt: now,
            lastSpokeAt: Math.max(daily.lastSpokeAt, now),
            updatedAt: Math.max(daily.updatedAt, now),
        });
    }
    confirmProactive(_messageId, now = this.now()) {
        const daily = this.readDaily(this.peerId, utcDayOf(now));
        if (this.deps.settings.enable)
            this.writeDaily({ ...daily, lastProactiveAt: now, updatedAt: now });
        return { ok: true, used: daily.proactiveUsed };
    }
    releaseProactive(reason, now = this.now()) {
        const daily = this.readDaily(this.peerId, utcDayOf(now));
        const used = Math.max(0, daily.proactiveUsed - 1);
        if (this.deps.settings.enable)
            this.writeDaily({ ...daily, proactiveUsed: used, updatedAt: now });
        this.deps.log.info('释放一次主动额度（%s）：今日已用 %d', reason, used);
        return { ok: true, used };
    }
    silence(now = this.now()) {
        const { lastSpokeAt } = this.readDaily(this.peerId, utcDayOf(now));
        return lastSpokeAt === 0 ? Infinity : now - lastSpokeAt;
    }
    get availableNow() { return this.db !== undefined; }
    get serviceKey() { return RELATIONSHIP_SERVICE_KEY; }
}
