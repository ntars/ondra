# 记忆链路（只读端到端视图）

> 记忆星图的「记忆链路」回答的是「这条记忆是怎么来的、和什么有关、有没有被想起」；
> 「召回时间线」回答的是「最近每一轮实际选入/没装入哪些记忆、来自哪个注入块」。
> 两者都只读本机数据，不改变写入、判重、衰减、召回或注入语义；没有数据时显示真实空态，
> 不摆示例节点。

## 链路定义

| 阶段 | 界面展示 | 真实数据来源 |
|---|---|---|
| 起点 · 来源原话 | 当前版本的可核对原话、说话角色与时间；没有则说明「当前版本没有可核对的原话」 | `loadMemoryHistory`：`v_memory_versions.evidence` 的引文与 `v_memory_sources` 中未撤回、说话人/角色归属一致且原文包含引文的 `memory_raw` 行 |
| 中间 · 当前记忆 | 事实正文、类别、显著度、修订次数、最初署名、记录时间 | `activeMemorySql` 的可见事实 + `v_fact_all` 的 `hits` / `times_said` / `revisions` / `by` |
| 中间关联 · 关联记忆 | 一跳相邻事实、关联类型（同主题/事件进展/共现/荒诞联想/人工批准或原始关系名）、权重、命中次数、人工保留/不进检索标记、建立时间 | `v_link_all`（`memory_link` 的只读视图）：`relation` / `weight` / `hits` / `approved` / `surreal` / `created_at` / `last_fired_at`；只取两端都在当前可见事实中的边，关联按无向处理 |
| 落点 · 回想 | 最近回想时间、命中次数、被提到次数 | `v_memory_active.last_hit_at` + `v_fact_all.hits` / `times_said` |

- 关联只表示两件事「会一起被想起」的强弱与历史，**不等同因果**；来源原话与事实正文都来自
  本机已核对记录，不在界面里另写副本。
- 关系名只翻译内核已登记的预设（`same_topic` / `continuation` / `cooccur` / `surreal` /
  `approved`）；未知关系原样展示，不编造语义；空关系显示「关联」。
- 关联查询保留星图原口径 `coalesce(approved, 1) = 1`，与画线一致；旧库的 `v_link_all`
  缺少关系/计数列或缺少 `v_fact_all` 统计列时退回基本快照（关系为空、计数为 0），
  不会把整张星图判成「读不到」。

## 逐轮召回时间线

数据现状（以代码为准）：

- **开发者模式的实时诊断**：`ChatClient.inspection`（`DeveloperJournal`）只在内存里保留最近
  32 轮，`ondra-filter-chain` 的 `turn-inspection.js` 把每轮 `memory` 摘要（used/budget/
  entries/suppressed/dropped/recallItems/recallSuppressed/recallDropped/inRequest）与可选
  回忆片段送给当前会话；注释明确「不写入 session、日志或 profile」，刷新/切换客户端即丢。
  它适合当轮排查，不能支撑按时间回看。
- **落盘的逐轮注入记账**：`ondra-prompt-inject` 每轮装箱后通过插件日志写四类结构化行到
  `~/.ondra/logs/ondra-code.log`（默认 info 级别）。**新格式**在预算行末尾追加会话/角色标识
  （旧格式没有这两个键，仍可解析）：
  - `inject.budget=… entries=… chars=… dropped=… over=… session=<id|-> persona=<id|->`
  - `inject.seg id=… items=… chars=… dropped=… core=…`
  - `inject.src id=… block=… lib=… by=… chars=…`
  - `inject.drop id=… block=… chars=… reason=…`

  标识来源与边界：会话取本轮 `context.agent?.session`（或 `context.session`）的 `id`；
  角色优先取 `ondra-persona-core.resolveId()`，再退到 `ondra-persona-loader.active()?.id`。
  两者都经 `ondra-inject-dedupe.begin()` 透传给 `Injection.render()`；取不到时写 `-`，不编造。
  只写标识 token（空白/控制字符/`=` 替换成 `_`，最长 128 字符），**不写查询、记忆正文或密钥**。
  这是只追加字段的向后兼容格式，不改召回/注入内容。

「召回时间线」读取这份日志尾部（最多 512 KB、最近 50 次注入），按 `inject.budget` 切分轮次：

| 字段 | 界面展示 | 说明 |
|---|---|---|
| 时间 | 该轮 `inject.budget` 行的本机时间 | 新旧格式都有 |
| 会话/角色 | 新格式显示 `会话 <session> · 角色 <persona>`；旧格式显示「旧格式（无角色/会话字段，按可见记忆过滤）」 | 标识只用于归属过滤，界面不展示其他角色/会话的标识 |
| 预算 | `预算已用 used / budget 字` | `entries` / `dropped` 是日志原始总数，含当前角色不可见或超出星图快照的条目 |
| 分段 | 各注入块的条数、字数、未展开数、是否核心段 | `promises`/`pinned`/`persons`/`anniversary`/`recall`/`lessons`/`ripple`/`resurface` |
| 选入 | 事实正文 + `命中块`（注入块）+ 来源表（`memory_fact`）+ 署名（`user`/`model`/`import`/`system`）+ 字数 | `id=mem:<factId>` 才对应记忆事实；`promise:` 等非事实条目只计数 |
| 未装入 | 事实正文 + `未装入原因`（`over-budget` 超出注入预算 / `block-cap` 超过单块条数上限 / `pool-denied` 记忆池不允许注入 / 原样未知原因）+ 命中块 + 字数 | 解释「为什么没进来」 |
| 严格归属 | 新格式轮次必须 `persona` 等于当前角色、`session` 等于当前会话（当前会话已知时）；旧格式退回可见记忆降级 | 见下 |

归属规则：

1. **新格式且两个字段齐全**：按当前角色 + 当前会话严格过滤。角色不符、或同角色其他会话
   的轮次隐藏并分别计数；对上的轮次里，条目仍只展开能对应当前星图可见事实的条目
   （已归档/删除/超出 64 条只计数），即使整轮可见 0 条也保留该轮并说明。
2. **新格式但字段值为 `-`**：内核记录时拿不到会话/角色，无法严格归属，隐藏并计数说明，
   不退回按可见事实猜测。
3. **当前会话未知**（例如内核尚未连接）：只按角色过滤并明确提示「当前会话尚未就绪，以下只按
   角色归属，未按会话收窄」，不假装按会话过滤过。
4. **旧格式（预算行没有 `session`/`persona` 键）**：沿用旧降级方式，只按当前星图可见事实
   过滤，界面明确标注「旧格式」并说明不能确认属于当前角色/会话；没有可见对应事实的旧轮次
   隐藏并计数。

- 入口：记忆星图页头（空态也有）的「召回时间线」；弹窗最新一轮默认展开，其余点时间展开。
- 条目可点击：打开对应事实的「记忆链路」弹窗，继续看来源原话/关联/回想；关闭后回到时间线。
- 空态与降级：日志不存在、空文件、没有 `inject.*` 行、坏行（跳过并说明行数）、尾部截断后
  缺预算行的孤儿明细、只有其他角色/其他会话/缺标识条目、读取异常，分别给出对应说明；
  不把坏行拼成假轮次。
- 局限：日志默认 `codeLevel=info`（若调成 `warn` 就没有记账）、轮转后早期记录会消失、
  写到同一秒的完全相同行可能被日志防写放大折叠、最多显示最近 50 次；日志没有逐条打分或
  召回路径权重，只有注入块/来源表/署名/字数/未装入原因；**旧日志或未升级内核的记录**没有
  `session/persona` 字段，只能按旧格式降级。

## 事件成员与阶段链

数据来源与现状（以代码与真实视图为准）：

- `memory_event_member` 由 `ondra-memory-graph` 的事件目录写入，主键 `fact_id`（一条事实至多属于一个主事件），列为 `version_id`、`event_id`、`owner_key`、`session_id`、`stage`、`at`、`ordinal`，可选列 `annotations`。
- 阶段：`open` 开端、`step` 进展、`milestone` 转折、`result` 结果、`reopen` 重新开始、`past` 此前结果（以后续为准）；未知值原样显示。
- `ondra-memory-graph` 的配置键 `event-annotations`（camel 别名 `eventAnnotations`）默认 `false`、`advancedOnly`，**只控制可选标注列与标注的使用**：开关关闭时仍写入/保留主事件成员与阶段；开启时 `EventDirectory` 给表补可空 `annotations` 列并写入匿名标注；停用后保留已写入的列但不再取用。本轮不改变该开关默认值与写入语义。
- 读取视图（本轮新增，归 `ondra-memory-core` 的 `EXTRA_DDL`，内核每次 `ensure()` 会 `CREATE VIEW IF NOT EXISTS`，旧库重启内核后补齐）：
  - `v_event_members`：稳定列 `fact_id, version_id, event_id, owner_key, session_id, stage, at, ordinal`。
  - `v_event_member_annotations`：`fact_id, annotations`。单独成视图是因为旧库没开过标注时表没有 `annotations` 列，若把它并进主视图会让整条查询因缺列失败。
- 读取与可见性边界：`loadMemoryEventSnapshot(visibleIds, personaId)` 只查上述视图。先按 `owner_key = 当前角色` 且 `fact_id in 当前星图可见快照 ids` 取当前事实的主事件，再按同 `owner_key`、`event_id` 和该事件的 `session_id` 取同事件成员；只有仍在当前可见快照内的事实会展示正文和参与排序，同角色同会话但不在快照里的成员只计数、不返回 id 或正文；其他角色、其他会话的成员不读取也不展示。
- 可选标注：仅当开关开启时查询 `v_event_member_annotations`，只展示摘要（报告/感受/猜测、聚焦、涉及人物、有变化、期间发生 N 件），不展开原文坐标或匿名人物编号；坏 JSON 行忽略并说明数量；开关关闭或缺少标注列/视图时明确提示，主事件成员仍可显示。
- 降级语义：缺库、缺 `v_event_members` 视图（旧库未重启内核）、缺 `memory_event_member` 表（尚未发生事件整理）、旧表缺阶段链列、坏行/跨会话冲突行分别给出说明并跳过，不伪造阶段或成员；没有登记事件成员时显示「这条记忆没有登记事件成员/阶段」。

界面行为：记忆链路的「事件阶段」区展示事件 id、当前阶段与在可见成员中的位置、按 `at`/`ordinal`/`factId` 排序的同事件成员（当前成员高亮，其余可点击切换链路并用「返回上一条」返回），以及同事件不可见成员计数、可见性边界说明、标注摘要与开关/降级说明。事件 id 是 UUID，表里没有事件标题/主题字段，界面不编造标题。

## 界面行为

- 记忆星图选中节点后，详情条给出「记忆链路」与「来源与变更」两个入口；页头给出
  「召回时间线」与「归档」。
- 「记忆链路」弹窗包含来源原话、当前记忆、事件阶段、关联记忆、回想状态；事件阶段里的同事件成员可点击切换到对应事实的链路。
- 「记忆链路」弹窗按「起点 → 当前记忆 → 中间关联 → 落点」排列；顶部条带汇总
  `关联 N 条` / `回想 N 次`。
- 关联行可点击：切换到相邻事实的链路，底部出现「返回上一条」可按轨迹返回。
- 空数据/无关联/无原话/来源读取失败分别给出对应说明；来源读取失败时仍展示快照中的
  当前记忆与关联，不把整条链路伪装成不存在。切换角色或会话时弹窗自动关闭。

## 验证

- 数据层：`test/memory_chain_test.dart` 在临时 SQLite 库里按 `test/support/memory_views.dart`
  建与生产一致的只读视图，核对事实统计字段、关联关系/权重/命中/标记、版本与原话来源，
  以及他人/自环/未批准关联被排除、旧视图缺列降级。
- 界面层：同一文件用 fake snapshot/loader 覆盖有链路、无关联、无原话、空数据与来源读取
  失败降级，并验证点击相邻事实后的追踪与返回。
- 召回时间线：`test/memory_injection_test.dart` 用临时日志覆盖真实 `inject.*` 格式解析、
  多轮倒序、新格式 `session/persona` 字段与缺失值、严格角色/会话过滤、旧格式降级、
  缺失/空/无记录/坏行/孤儿明细降级、跨角色与缺失事实过滤；widget 覆盖新格式严格归属、
  旧格式标注、隐藏其他角色/会话、会话未知降级、选入/未装入原因、折叠展开、点击跳
  「记忆链路」、无日志空态、只有其他角色记录、读取失败。
- 事件阶段链：`test/memory_event_test.dart` 用临时 SQLite 建 `memory_event_member` 与只读视图，
  覆盖可见成员/阶段顺序、其他角色/会话过滤与同会话不可见成员计数、开关关闭不读标注、开启读摘要
  与坏标注忽略、配置字段自动识别、缺库/缺视图/缺表/旧表缺列/缺标注列降级；widget 覆盖
  事件/阶段/成员顺序/标注展示、点击同事件成员切换与返回、无事件与开关关闭空态、旧库与
  读取失败降级。
- 内核记账：`tool/check_inject_attribution.mjs` 直接跑真实 `Injection.render()` 与
  `Dedupe.begin()`，确认预算行追加 `session/persona`、缺失写 `-`、标识净化/限长、
  正文/查询/密钥不入日志、去重透传与 prompt-inject 接线在位。
- 只读约束：Dart 侧仍全部走 `v_*` 视图（`tool/check_dart_table_access.py`），日志只读；
  新增逻辑不触碰 `memory_fact` / `memory_link` 基表，不写日志或数据库。

## 仍未覆盖

- 事件成员表只有单一主事件（主键 `fact_id`）；实验中的一条记忆多事件归属没有启用，界面
  也只展示主事件链。事件 id 没有标题/主题列，只显示 UUID；同事件成员的可见位置按当前快照
  排序，不把隐藏成员计入名次。
- 事件阶段链没有做当前版本号交叉核对（内核改口/撤回时会删成员）；若旧库残留过期成员行，
  界面只按视图内容展示。
- 新格式严格归属需要内核重连后产生的新日志；旧日志或未升级内核只有旧格式，仍按可见记忆
  降级并明确标注；跨角色历史不会补写归属字段。
- 时间线只有注入块/来源表/署名/字数/未装入原因，没有每条的排序分数或完整召回路径；
  这些字段目前只在内存诊断报告与插件内部，未落盘。
- 旧版真实用户库（缺少新版视图列）只通过旧视图夹具验证降级；真机旧档升级仍建议先备份。
