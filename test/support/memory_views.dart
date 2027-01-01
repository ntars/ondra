/// 测试夹具：与生产一致的记忆视图 DDL。
///
/// **为什么要有这个文件**：判据 4 要求 Dart 只读视图、不读基表
/// （`grep -rn "from memory_fact\|from memory_raw" lib --include=*.dart` 返回空）。
/// 界面改成读视图之后，如果测试库只建基表、不建视图，
/// 那些测试读到的就是「no such table: v_fact_all」——
/// 看起来像界面坏了，其实是**夹具与生产 schema 不一致**。
///
/// 这里把视图 DDL 抽成唯一一份，两边测试共用：
/// 生产改视图（`plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/schema.js`
/// 的 `EXTRA_DDL`）时，这里必须同步改，否则测试与生产又开始各说各话。
///
/// 注意 `v_emotion_current` 不在这里：它归 `ondra-emotion-core`（拥有 `emotion_state`），
/// 由各测试自己按需补。
library;

/// 六张记忆视图（`memory_fact` / `memory_raw` / `memory_clue` / `memory_link` 上的只读面）。
///
/// `v_clue` 引用 `memory_clue` 表；SQLite 允许创建引用尚不存在表的视图
/// （查询时才报错），所以夹具里没建 `memory_clue` 也不会让这段脚本失败。
const String memoryViewDdl = '''
create view if not exists v_memory_active as
select id, category, text, salience, created_at, last_hit_at from memory_fact
 where status='active' and archived=0 and sealed=0 and text is not null and text<>'';

create view if not exists v_stats as
select (select count(*) from memory_fact) facts,
       (select count(*) from memory_fact where status='active') active,
       (select count(*) from memory_fact where category='anchor' and status='active') core,
       (select count(*) from memory_link) links;

create view if not exists v_clue as
select c.fact_id, c.keywords, c.one_line, c.scene, f.status
  from memory_clue c left join memory_fact f on f.id=c.fact_id;

create view if not exists v_raw_all as
select id, turn_id, role, text, created_at, meta from memory_raw;

create view if not exists v_fact_all as
select id, kind, category, channel, text, summary, subject, salience, arousal,
       stability_hours, stability_mult, times_said, hits, revisions,
       created_at, last_seen_at, last_hit_at, old_text, evidence,
       status, by, happened_at, source_raw_id,
       archived, sealed
  from memory_fact;

create view if not exists v_link_all as
select id, from_id, to_id, relation, weight, hits, last_fired_at,
       decayed_at, created_at, approved, surreal
  from memory_link;

create view if not exists v_event_members as
select fact_id, version_id, event_id, owner_key, session_id, stage, at, ordinal, is_primary
  from memory_event_member;

create view if not exists v_event_member_annotations as
select fact_id, annotations from memory_event_member where annotations is not null;
''';

/// 新版记忆视图单独提供，让旧版库也能真实地覆盖迁移前场景。
const String memoryScopeDdl = '''
CREATE VIEW IF NOT EXISTS v_memory_owners AS
     SELECT id, owner_key, scope, scope_group, trust_score, conflict_flag, prior_texts, source_claims FROM memory_fact;

CREATE VIEW IF NOT EXISTS v_memory_versions AS
     SELECT id, fact_id, version, op, text, summary, tags, evidence, source_raw_id,
            reason, by, replaced_at, superseded_by FROM memory_revision;

CREATE VIEW IF NOT EXISTS v_memory_sources AS
     SELECT id, turn_id, role, text, created_at, meta, redacted FROM memory_raw;
''';

/// 基础夹具没有归属和版本表，保留这些库覆盖真实的旧格式。
const String upgradeMemoryFixtureDdl = '''
alter table memory_fact add column owner_key text;
alter table memory_fact add column scope text not null default 'private';
alter table memory_fact add column scope_group text not null default '';
alter table memory_fact add column trust_score real not null default 1;
alter table memory_fact add column conflict_flag integer not null default 0;
alter table memory_fact add column prior_texts text;
alter table memory_fact add column source_claims text;
alter table memory_raw add column redacted integer not null default 0;
create table memory_revision (
  id text primary key, fact_id text not null, version integer not null, op text not null,
  text text not null, summary text, tags text, evidence text, source_raw_id text,
  reason text, by text not null, replaced_at integer not null, superseded_by integer
) strict;
create unique index idx_rev_live on memory_revision(fact_id) where superseded_by is null;
$memoryScopeDdl
''';

/// `memory_fact` 补出来的三列（手册 §6.1.2）。
///
/// 判据 5 之后 `status` 是唯一状态真源，`archived`/`sealed` 是它的单向派生。
/// 测试夹具里显式建这三列，才能让 `v_fact_all` 建得出来、让读数走 `status`。
const String memoryFactNewColumns = '''
  status text not null default 'active',
  by text not null default 'model',
  happened_at integer,
''';
