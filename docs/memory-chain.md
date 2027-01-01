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
  `~/.ondra/logs/ondra-code.log`（默认 info 级别）。**新格式**在预算行末尾追加会话/角色标识，
  并在 `inject.src` / `inject.drop` 行尾追加逐条权重、召回路径、逐通道明细与五/六因子
  （旧格式没有这些键，仍可解析）：
  - `inject.budget=… entries=… chars=… dropped=… over=… session=<id|-> persona=<id|->`
  - `inject.seg id=… items=… chars=… dropped=… core=…`
  - `inject.src id=… block=… lib=… by=… chars=… weight=… via=… score=… paths=… fac=… inject=… ifac=…`
  - `inject.drop id=… block=… chars=… reason=… weight=… via=… score=… paths=… fac=… inject=… ifac=…`

  逐条打分、召回路径与因子字段（只追加在行尾，旧字段顺序不变）：
  - `weight`：候选的注入权重，按「块基准分 − 块内名次」计算（`promises` 从 1000 递减、
    `pinned` 从 1100 递减、`persons` 600、`anniversary` 350、`recall` 500、`lessons` 400、
    `ripple` 300、`resurface` 200）；缺失或非有限数字写 `-`。
  - `via`：召回通道，按 `ondra-memory-recall` 的 `hit.paths` 顺序去重后用 `:` 连接
    （如 `bigram:graph`）；最多 8 个通道、单个通道名限 24 字符、整串限 128 字符；非召回
    条目或缺失写 `-`。
  - `score`：召回排序分 `hit.score`（默认 RRF 模式下是融合分，`fuse=weighted` 时是五因子
    加权分），四舍五入到 6 位小数；非召回条目或缺失写 `-`。
  - `paths`：逐通道路径明细，按 `hit.paths` 原顺序写成 `channel:rank:raw:rrf|...`
    （如 `bigram:1:4.2:0.016393|graph:2:1:0.016394`）；通道名净化规则与 `via` 相同
    （空白/控制字符/`=`/`:` 替换为 `_`，单个最长 24 字符），同名通道只保留第一条
    （实际召回每个通道至多一条路径），最多 8 条、整串最长 512 字符；`rank` / `raw` / `rrf`
    缺失或非有限数字写 `-`，没有任何有效路径写 `-`。
  - `fac`：五因子，固定顺序 `semantic,keyword,graph,importance,freshness`
    （语义,关键词,图谱,重要,新鲜；逗号分隔），来自 `hit.factors`；`semantic` / `graph`
    可为 null，缺失或非有限数字写 `-`（如 `fac=-,0.5,0.25,0.8,0.9`）；没有因子时整串写
    `-,-,-,-,-`。
  - `inject`：注入分 `hit.inject`（六因子乘积，与融合分 `score` 是两套口径），四舍五入到
    6 位小数；缺失或非有限数字写 `-`。
  - `ifac`：六因子，固定顺序 `wLayer,matchPath,decayShort,cooldown,mood,ctx`
    （层级,匹配,衰减,冷却,情绪,语境；逗号分隔），来自 `hit.injectFactors`；缺失或非有限数字
    写 `-`（如 `ifac=0.4,0.045,1,0.3,1.3,1.5`）；没有六因子时整串写 `-,-,-,-,-,-`。
  - 只有来自召回（`recall` 块或带 `hit.paths` 的条目）才记录 `via` / `score` / `paths` /
    `fac` / `inject` / `ifac`；非召回条目（钉住、周年、承诺等）一律写 `-`，不编造。
    `inject.drop` 的 `block-cap` / `over-budget` / `pool-denied` 也带原候选的
    `weight` / `via` / `score` / `paths` / `fac` / `inject` / `ifac`。
  - 字段值做净化与限长：数值只接受有限数字（缺失/NaN/Infinity 写 `-`），通道名里的
    空白/控制字符/`=`/`:` 替换为 `_`；**只写权重、通道名、因子名与数字，不写记忆正文、
    查询或密钥**。旧日志没有这些键（或新字段全部缺失/无法解析）时，界面明确标注
    「旧日志没有逐条打分/路径明细」，不伪造 0 或假路径。

  标识来源与边界：宿主桌面会话取本轮 `context.agent?.session`（或 `context.session`）的 `id`；
  角色优先取 `ondra-persona-core.resolveId()`，再退到 `ondra-persona-loader.active()?.id`。
  两者都经 `ondra-inject-dedupe.begin()` 透传给 `Injection.render()`；取不到时写 `-`，不编造。
  通道对话（bot-core → `ondra-dialogue`）的 `session` 取通道对话编号
  `bot-<sha256(threadKey)[:60]>`（同一 threadKey 稳定、只含安全 token），角色取同一当前人设，
  同样按新格式写 `session=<id> persona=<id>`；召回时间线按原格式解析并按当前角色/会话严格
  归属，通道轮次归属到该通道会话，不会混进桌面会话（桌面界面暂无通道会话视角，见下）。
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
| 打分/路径 | 条目尾部显示 `权重 N`、`召回路径 a → b`、`融合分 X`；另有一行「打分与召回路径：…」逐项列出逐通道 `rank`/`raw`/`rrf`、五因子、融合分、注入分与六因子；非召回条目显示「无召回路径」；旧日志或明细全缺失显示「旧日志没有逐条打分/路径明细」 | 来自 `inject.src` / `inject.drop` 行尾的 `weight` / `via` / `score` / `paths` / `fac` / `inject` / `ifac`；缺失或坏值不伪造 |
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
  写到同一秒的完全相同行可能被日志防写放大折叠、最多显示最近 50 次；**新格式**日志已含
  逐条权重、召回通道、融合分、逐通道 `rank` / `raw` / `rrf`、五因子与六因子/注入分
  （只写元数据，不写正文/查询/密钥），但**旧日志或未升级内核的记录**没有这些字段（上一版
  只落盘了 `weight` / `via` / `score`），界面明确标注「旧日志没有逐条打分/路径明细」；
  **旧日志或未升级内核的记录**没有 `session/persona` 字段，只能按旧格式降级。

## 群聊回看与窗口 scope

- 窗口 scope 由会话元数据解析：`ondra-bot-core` 的 `threadKey` 形状为
  `<platform>:<botId>:<chatType>:<chatId>[#<senderId>]`，群聊取 `chatId` 作为群 id，
  `#senderId` 只用于线程隔离、不参与可见范围；宿主 session 元数据还支持
  `chatType`+`chatId`、`groupId`、显式 `scope`（可位于 `metadata` / `meta` / `header` /
  `options` / `chat` / `group` 下）。私聊与桌面会话退回默认三档。
- `prompt-inject` 的 `lib/scope.js` 是 `memory-recall/lib/scope-model.js` 的结构对位镜像
  （§18.5 不跨插件 import，由 `tool/check_group_scope_wiring.mjs` 对拍）：群窗口可见
  「本群 `group:<id>` + `private`/`owner`/`public`」，非群/未知窗口看不到任何群记忆；
  空/坏群 id、缺失群号的老群记录与互相冲突的元数据一律退回默认三档（空 id 不是万能 key，
  sender 不顶包）。
- 接线：`prompt-inject` 把 `scope` 放进请求并透传给 `inject-dedupe.begin()`（去重服务透传
  `request.scope`）与 `Injection.render()`；`blocks.js` 把 `scope` 传给 `recall.search()`，
  并把 `visibleScopes(windowScope)` 交给 `listFacts()` / `dueForResurfacing()`（scope 进
  查询条件，不硬编码三档、不拉全量再过滤）；`service.js` 用 `recordVisible()` 取代旧的
  `row.scope === 'group'` 一刀切，隐藏条目写进 `plan.hidden` 与 `scope-hidden` 降级说明并
  计数（不写记忆正文）。`memory-recall` 的 `loadCorpus(windowScope)` 与
  `ensureIndex(corpus, at, windowScope)`（缓存键带 scope）按窗口走，`lookupIndex` 复用同一份
  窗口语料。
- 通道桥接读取侧（`ondra-dialogue` / `prompt-inject`）：`Injection.plan/render` 优先用显式
  `request.scope` / `request.windowScope`；未给时从 `request.context` 调用本插件自己的
  `windowScopeOf` 解析（不复制第二套规则）。`ondra-dialogue` 只在输入带 `threadKey` 的通道
  回合调用 `inject.render({ query, context: { threadKey, platform, messageId }, sessionId:
  conversation.id, personaId })`，把返回正文作为易变段 `{ id: 'memory', order: 100 }` 与
  调用方原有 `tail` 合并后进入 `buildMessages()`（位于历史之后、本轮输入之前）；冻结前缀
  `conversation.system` 不变，注入失败只记 warn 不改变成功/失败/中止语义；无 `threadKey`
  的桌面/宿主回合完全不接入。
- 写入侧（`memory-intake` / `memory-extract` / `memory-core`）：`memory-intake` 用
  `lib/scope.js`（`prompt-inject/lib/scope.js` 的结构对位镜像）解析会话元数据，队列条目持久化
  scope 并按 scope 分区批次；提炼请求带 `scope`（群聊 `group:<群id>`、私聊/桌面 `private`）
  与 `groupId`。`memory-extract` 在 `allowGroup=false`（默认）仍按 `group-chatter` 拒绝群聊
  提炼（准入红线）；`allowGroup=true` 时写 `scope='group'` + `scopeGroup=<群id>`，群 id
  缺失/非法/冲突按 `group-scope-invalid` 拒绝写入（不落 `private`、不落空群 `group`），
  非群会话仍落 `private`。`memory-core.addFact` 显式接受 `scopeGroup`/`scope_group`（也可由
  `chatId`/`meta.chatId` 的 `group:<id>` 或 `scope='group:<id>'` 派生；空白/冲突落空串，
  非群记录恒为空串），`scope_group` 只在 `scope='group'` 时落库。判重落库透传
  `scope`/`scopeGroup` 且跨群同文不合并；承诺事实继承群 scope（群聊默认不采集承诺/待办）；
  失败补写与 `recheck()` 保留原 scope。
- 通道桥接写入侧（`ondra-dialogue` → `memory-intake`）：`Dialogue.turn()` 只在整轮提交
  分支（`stop === 'stop' || stop === 'length'`，历史提交与压缩之后）调用
  `recordChannelTurn()`；失败/中止/空流不写。`recordChannelTurn()` 以 fire-and-forget 调
  `intake.ingest(turn, sinceLastTurn)`（不 await，异常只 warn，不阻塞回复），turn 带
  `turnId = <conversationId>#<messageId>`、`at`、`lines`（用户原文 + 已提交助手正文）、
  `historyOwner: { personaId, sessionId: conversationId }`、`exchange`（有 messageId 时）
  与真实 `threadKey` / `platform` / `messageId` 元数据；窗口 scope 不在 dialogue 解析，
  交给 intake 的 `scopeDecisionOf`（`threadKey` → `group:<群id>` / `private` / 非法群意图）。
  dialogue 用 `recordedTurns`（上限 2048）按 `threadKey + messageId` 拦截同一轮重复提交；
  bot-core 入站幂等与 memory-core 原文 `messageId` 去重仍是前两道闸。
- 通道写入落库结果：群聊 `allowGroup=false`（默认）时 extract 按 `group-chatter` 拒绝提炼
  （不落 `private`、不落空群 `group`，事实数为 0）；`allowGroup=true` 且群 id 合法时事实落
  `scope='group'` + `scopeGroup=<群id>`；私聊落 `scope='private'` 且 `scopeGroup=''`。
  群窗口只读回本群 + 默认三档，跨群与私聊窗口看不到群事实（与读取侧白名单一致）。
- 成员权限边界：`memory_fact` 没有成员/发送者列，成员级权限未实现，安全默认是群级 scope
  （同群共享本群记忆，跨群/跨会话不进来）；`private`/`owner`/`public` 在群窗口仍可见是
  D-11 的刻意取舍。
- 群窗口通道一致性（第二十轮）：`memory-vector` / `memory-recognition` /
  `memory-humanlike` / `memory-prospective` 各带一份与 `memory-recall/lib/scope-model.js`
  结构对位的 `lib/scope.js` 镜像（`tool/check_group_scope_channels.mjs` 逐项对拍）。向量
  `vector_doc` 增加 `scope`/`scope_group` 列，`sync()` 不再排除群记录（缺群号旧群不进索引），
  `search()`/`hybridSearch()` 按窗口 scope 过滤字面/混合/向量（含 IVF）路径且 `limit` 在过滤后
  生效；旧持久化行缺 scope 按既有口径降级为 public 并在日志/`stats().legacyScoped` 说明。
  recognition 按 `corpusKeyOf(windowScope)` 分开缓存索引，`collect()` 把 `visibleScopes()`
  放进 `listFacts` 查询条件并用 `recordVisible` 复核，`indexBlock`/`search`/`recognize`/
  `explain` 都接受窗口 scope；`memory-core.countFacts()` 支持群白名单 SQL 计数。humanlike
  固定回忆建池、勾起候选与联想扩散都按窗口 scope 过滤（prompt-inject 块⑦把 windowScope
  传给 `ripple()`）；`memory-recall` 把窗口 scope 透传给向量/再认探测。旧数据缺 scope 按
  public 降级，缺群号旧群任何窗口不可见。
- 承诺/待办 scope 隔离（第二十轮）：`memory_promise` 与 `working_todo` 增加
  `scope`/`scope_group` 列（旧库补列默认空串 → 按既有口径降级为 public；旧行本属默认三档）；
  群聊默认仍不采集承诺/待办（`allowGroup=false` 红线不放松），`allowGroup=true` 产生的群承诺/
  待办落 `scope='group'` + `scopeGroup=<群id>`，缺群 id 显式拒绝（不落 private、不落万能
  group）。`listOpen`/`listTodos`/`dueForReminder`/`dueDeadlines`/`overdue`/`promiseOf`/
  `todoOf`/`statusForFact`/`completeByText`/`remindThen` 按窗口 scope 隔离（缺省 = 默认三档，
  不含群）；`v_promise_deadlines` 重建并排除 `scope='group'`；prompt-inject 块①与
  `proactive-reason.collect()` 按窗口 scope 取用；intake 的承诺查重/完成/提醒偏好与
  prospective 的复核路径都透传窗口 scope。
- 仍未做：`private` 档内部仍不能按不同私聊会话区分；通道会话的召回时间线视角
  （`session=bot-…` 与桌面会话 id 形式不同，桌面时间线严格按当前桌面会话过滤，不会展示
  通道轮次，也不误归属）；群窗口语境因子仍按粗档 `scope` 比较（不影响隔离，只影响同窗加权）；
  humanlike 固定回忆 `dice()` 接口支持 scope 但仓内暂无生产调用方（由宿主定时触发）。

## 事件成员与阶段链

数据来源与现状（以代码与真实视图为准）：

- `memory_event_member` 由 `ondra-memory-graph` 的事件目录写入，主键是 `(fact_id, event_id)`：**一条事实可以同时属于多个事件**，同一条事实在不同事件里的 `stage`、`ordinal`、`at` 各自独立存储。列为 `fact_id`、`event_id`、`version_id`、`owner_key`、`session_id`、`stage`、`at`、`ordinal`、`is_primary`，可选列 `annotations`；索引含 `(owner_key, session_id, at)`、`(owner_key, event_id, at, ordinal)` 与 `(owner_key, fact_id, is_primary)`。
- **主事件规则**：`is_primary=1` 标出该事实的主事件成员，每条事实至多一行主事件；附加归属行 `is_primary=0`。旧库迁移出来的成员行全部标为 `is_primary=1`。若视图/坏数据里缺标记或有多个主事件标记，按 `at`、`ordinal`、`event_id` 升序确定性推导一个主事件，不依赖数据库返回行序。
- 写入：`EventDirectory.attach()` 支持同一事实加入第二个事件（提炼侧可在 `event` 里用可选的 `also` 引用旧资料中已有的 `R` 编号；旧输出只给单个 `event` 时照常只写主事件）。同一事实各事件的成员行独立写入；新结果/重启只把**本次写入事件**里的旧 `result` 标为 `past`，不改同一事实在其他事件的成员。版本不符、目标事件不存在、歧义或引文/证据核验失败时整组不写半截。
- 清理：`removeMember()`（改口、撤回触发）与 `detach()`（明确拆出）删除该事实的**全部事件归属**（不只主事件），并保留其他成员；旧 `continuation` 边仍由 `detach()` 一并解除。
- 标注归属：`event-annotations` 的可选 `annotations` **跟随主事件成员行**（`is_primary=1`）。附加归属行不带标注；开关关闭时仍写入/保留全部事件成员与阶段，只停用标注列与标注读取；写入时只给主事件成员补标注，读取时也只读主事件成员行。
- 阶段：`open` 开端、`step` 进展、`milestone` 转折、`result` 结果、`reopen` 重新开始、`past` 此前结果（以后续为准）；未知值原样显示。
- `ondra-memory-graph` 的配置键 `event-annotations`（camel 别名 `eventAnnotations`）默认 `false`、`advancedOnly`，**只控制可选标注列与标注的使用**：开关关闭时仍写入/保留事件成员与阶段；开启时 `EventDirectory` 给表补可空 `annotations` 列并写入匿名标注；停用后保留已写入的列但不再取用。本轮不改变该开关默认值与写入语义。
- 读取视图（归 `ondra-memory-core` 的 `EXTRA_DDL`）：
  - `v_event_members`：`fact_id, version_id, event_id, owner_key, session_id, stage, at, ordinal, is_primary`。
  - `v_event_member_annotations`：`fact_id, annotations`（只返回非空标注）。单独成视图是因为旧库没开过标注时表没有 `annotations` 列，若把它并进主视图会让整条查询因缺列失败。
  - 旧库里的 `CREATE VIEW IF NOT EXISTS` 不会更新列清单，所以内核每次 `ensure()` 先 `DROP VIEW IF EXISTS` 再按当前定义重建这两张只读视图；视图没有数据，重建不丢信息。内核尚未重启、旧视图仍在时，Dart 读取会按旧列回退并给出说明。
- **旧库迁移**：内核 `ensure()` 重启时，`ondra-memory-graph` 检查 `memory_event_member` 的真实主键与列。旧单主键 `fact_id` 表在 SQLite 上先校验旧行（必要列齐全、无重复 `(fact_id, event_id)`、无空值、无未登记多余列），再在事务内建新表复制数据（旧行 `is_primary=1`、保留已有 `annotations` 列与值）、比对行数、删旧表改名、重建索引与两张只读视图；任何一步失败都回滚并保留旧表，事件目录如实降级（不写入、不分组，只记警告）。旧表缺列/多余列/重复键不做猜测迁移，保留旧表并说明。
- 读取与可见性边界：`loadMemoryEventSnapshot(visibleIds, personaId)` 只查上述视图。先按 `owner_key = 当前角色` 且 `fact_id in 当前星图可见快照 ids` 取当前事实的全部事件归属（`byFactMembers`）并确定性选出主事件（`byFact`），再按同 `owner_key`、`event_id` 和该事件的 `session_id` 取同事件成员；只有仍在当前可见快照内的事实会展示正文和参与排序，同角色同会话但不在快照里的成员只计数、不返回 id 或正文；其他角色、其他会话的成员不读取也不展示。同一事件混入不同会话的坏行跳过并计数。
- 可选标注：仅当开关开启时查询 `v_event_member_annotations`，只展示摘要（报告/感受/猜测、聚焦、涉及人物、有变化、期间发生 N 件），不展开原文坐标或匿名人物编号；坏 JSON 行忽略并说明数量；开关关闭或缺少标注列/视图时明确提示，主事件成员仍可显示。
- 降级语义：缺库、缺 `v_event_members` 视图（旧库未重启内核）、缺 `memory_event_member` 表（尚未发生事件整理）、旧表缺阶段链列、旧视图缺 `is_primary`（按 `at`/`ordinal`/`event_id` 推导主事件并给出说明）、坏行/跨会话冲突行分别给出说明并跳过，不伪造阶段或成员；没有登记事件成员时显示「这条记忆没有登记事件成员/阶段」。
- 召回侧：`index()` 对同一事实的多条成员行按主事件确定性分组；`pastResults()` 只看主事件成员是否为 `past`；`references()` 按主事件取材，但会读取该事实所有事件归属关联的近期事件编号；`repeatedResult()` 按 `(fact_id, event_id)` 精确核对目标事件成员；`describeHits()` 沿用主事件成员的标注。多行不会导致崩溃或随机选取。

界面行为：记忆链路的「事件阶段」区展示这条记忆的全部可见事件归属（主事件在前、其他事件按时间/顺序/事件编号排列，分节显示「主事件 · 事件 id」/「其他事件 · 事件 id」）。每节展示当前阶段与在可见成员中的位置、按 `at`/`ordinal`/`factId` 排序的同事件成员（当前成员高亮，其余可点击切换链路并用「返回上一条」返回），以及同事件不可见成员计数、可见性边界说明、标注摘要与开关/降级说明；单事件时保持原有单节展示。事件 id 是 UUID，表里没有事件标题/主题字段，界面不编造标题。

## 界面行为

- 记忆星图选中节点后，详情条给出「记忆链路」与「来源与变更」两个入口；页头给出
  「召回时间线」与「归档」。
- 「记忆链路」弹窗包含来源原话、当前记忆、事件阶段、关联记忆、回想状态；事件阶段里的同事件成员可点击切换到对应事实的链路。
- 「记忆链路」弹窗按「起点 → 当前记忆 → 中间关联 → 落点」排列；顶部条带汇总
  `关联 N 条` / `回想 N 次`。
- 关联行可点击：切换到相邻事实的链路，底部出现「返回上一条」可按轨迹返回。
- 空数据/无关联/无原话/来源读取失败分别给出对应说明；来源读取失败时仍展示快照中的
  当前记忆与关联，不把整条链路伪装成不存在。
- 作用域切换：切换角色时所有记忆弹窗自动关闭；切换会话（新建对话 / 清空历史等）时
  「记忆链路」「来源与变更」「归档」弹窗自动关闭；「召回时间线」不关闭，而是按新会话
  重新读取日志并按当前角色 + 新会话重新过滤（迟到的上一会话读取结果会被丢弃）。

## 验证

- 数据层：`test/memory_chain_test.dart` 在临时 SQLite 库里按 `test/support/memory_views.dart`
  建与生产一致的只读视图，核对事实统计字段、关联关系/权重/命中/标记、版本与原话来源，
  以及他人/自环/未批准关联被排除、旧视图缺列降级。
- 界面层：同一文件用 fake snapshot/loader 覆盖有链路、无关联、无原话、空数据与来源读取
  失败降级，并验证点击相邻事实后的追踪与返回；另覆盖新建对话切换会话时记忆链路弹窗自动关闭。
- 召回时间线：`test/memory_injection_test.dart` 用临时日志覆盖真实 `inject.*` 格式解析、
  多轮倒序、新格式 `session/persona` 字段与缺失值、严格角色/会话过滤、旧格式降级、
  缺失/空/无记录/坏行/孤儿明细降级、跨角色与缺失事实过滤、逐条 `weight`/`via`/`score`
  与逐通道 `paths` / 五因子 `fac` / 注入分 `inject` / 六因子 `ifac` 解析（含旧日志缺失、
  坏值/非有限数字、通道去重与最多 8 条、旧格式与全缺失明细标注）；widget 覆盖新格式严格
  归属、旧格式标注、隐藏其他角色/会话、会话未知降级、选入/未装入原因、逐条打分与召回
  路径展示（旧日志明确标注没有逐条打分/路径明细）、逐通道与五/六因子明细展示、折叠展开、
  点击跳「记忆链路」、无日志空态、只有其他角色记录、读取失败，以及新建对话切换会话后
  时间线自动刷新且不残留上一会话轮次。
- 事件阶段链：`test/memory_event_test.dart` 用临时 SQLite 建 `memory_event_member` 与只读视图，
  覆盖可见成员/阶段顺序、其他角色/会话过滤与同会话不可见成员计数、一条事实多事件归属（主事件 +
  附加事件阶段/顺序独立、按事件隐藏计数、标注只跟主事件）、旧视图缺 `is_primary` 时按顺序推导主事件
  并说明降级、开关关闭不读标注、开启读摘要与坏标注忽略、配置字段自动识别、缺库/缺视图/缺表/旧表
  缺列/缺标注列降级；widget 覆盖事件/阶段/成员顺序/标注展示、点击同事件成员切换与返回、多事件
  分节展示与当前成员高亮/切换返回、无事件与开关关闭空态、旧库与读取失败降级。
- 事件成员内核：`test/memory_events_test.mjs` 与 `test/memory_event_annotations_test.mjs` 覆盖
  同一事实加入两个事件（含 `event.also` 与直接 `attach` 已有事实）、旧单主键表在 ensure 时迁移为
  复合主键并保留成员行/标注/重建视图、旧表缺列/多余列时保留旧表并降级、新结果只调整本事件旧结果、
  `pastResults` 按主事件判定、改口/撤回/拆出清理全部归属、隐私与角色/会话边界、标注只跟主事件成员。
- 内核记账：`tool/check_inject_attribution.mjs` 直接跑真实 `Injection.render()` 与
  `Dedupe.begin()`，确认预算行追加 `session/persona`、缺失写 `-`、标识净化/限长、
  正文/查询/密钥不入日志、去重透传与 prompt-inject 接线在位，以及 `inject.src` / `inject.drop`
  行尾的逐条 `weight` / `via` / `score` / `paths` / `fac` / `inject` / `ifac`（旧字段顺序
  不变、召回条目带真实通道/路径/因子、非召回写 `-`、三种未装入原因都带元数据、坏值/非数字
  写 `-`、路径通道去重与最多 8 条/限长 24 字符、五/六因子固定 5/6 项、正文/查询/密钥不入账）。
- 群聊回看与窗口 scope：`test/group_scope_injection_test.mjs` 用真实 `Injection.render()` +
  真实 `MemoryRepository` / `RecallRepository`（内存 SQLite）覆盖群窗口只看本群 + 默认三档、
  私聊/桌面窗口排除群记忆、空/坏群 id 与缺群号旧记录降级、缓存键带 scope、去重透传与
  `plan.hidden` 计数；`tool/check_group_scope_wiring.mjs` 对拍两侧 scope 镜像、解析 bot-core
  `threadKey` 与宿主 session 元数据、验证白名单过滤计数与源码接线反证。
- 群聊写入侧 scope：`test/group_scope_write_test.mjs`（6 个测试）用真实 `MemoryRepository` /
  `MemoryExtractor` / `MemoryDedupe` / `memory-intake` 覆盖群会话落 `group:<id>`、非群落
  private、`allowGroup=false` 拒绝且不落 private、群 id 缺失/非法/冲突降级、判重透传与
  跨群不合并、承诺默认不采集/允许时继承群 scope、`session/event` 元数据路径与群窗口回看
  端到端；`tool/check_group_scope_write.mjs`（61 项）对拍 intake/extract/prompt-inject 的
  scope 解析、真 SQLite 写入契约、extract 运行时拒绝/落库与源码接线反证。
- 群窗口通道与承诺/待办隔离（第二十轮）：`test/group_scope_channels_test.mjs`（5 个测试）
  用真实 `MemoryRepository` / `VectorRepository` / `RecognitionRepository` /
  `HumanlikeRepository` / `ProspectiveRepository` / `RecallRepository`（内存 SQLite）覆盖
  向量/再认/humanlike 群窗口可见本群 + 默认三档、非群与跨群不可见、缓存/索引键带 scope、
  旧索引缺 scope 列与旧承诺/待办表补列降级、群承诺/待办默认窗口不提醒不显示、跨群不可见、
  缺群 id 拒绝、prompt-inject 块①与 proactive-reason 收集隔离、recall 透传窗口 scope；
  `tool/check_group_scope_channels.mjs`（66 项）对拍四个新 scope 镜像、真 SQLite 向量/承诺
  持久化隔离、recognition 查询条件与分键索引、humanlike 三路过滤、桌面唤醒视图排除群约定，
  并带源码接线与负向反证。
- 通道对话读写桥接：`test/channel_memory_bridge_test.mjs`（7 个测试）用真实 `BotCore` /
  `Dialogue` / `Injection` / `memory-intake` / `MemoryExtractor` / `MemoryRepository`
  （内存 SQLite）覆盖通道群聊读本群不读别群、私聊不读群、稳定前缀不变、注入账新格式
  session/persona、`allowGroup=true` 群/私聊落库与读回隔离、`allowGroup=false` 拒绝提炼、
  失败/中止不写、同一轮不重复写入、无 threadKey 桌面回合不接入，以及 bot-core 入站到
  dialogue 的真实闭环；`tool/check_channel_memory_bridge.mjs`（33 项）验证 prompt-inject
  从 `request.context` 解析窗口 scope（显式 scope 优先、日志不泄露正文）、dialogue 接线
  与反证（context 透传 / tail 并入 / 提交分支写入 / 去重判断删掉任一处判红）。
- 只读约束：Dart 侧仍全部走 `v_*` 视图（`tool/check_dart_table_access.py`），日志只读；
  新增逻辑不触碰 `memory_fact` / `memory_link` 基表，不写日志或数据库。

## 仍未覆盖

- 一条记忆多事件归属已启用（主键 `(fact_id, event_id)` + `is_primary`、迁移、只读视图与界面分节），
  但召回选段/分组仍按主事件确定性选取，附加事件归属不单独参与召回分组；事件 id 没有标题/主题列，
  只显示 UUID；同事件成员的可见位置按当前快照排序，不把隐藏成员计入名次。
- 旧库迁移只在 SQLite 上执行（`ondra-memory-graph` 实际只接 SQLite 与内存兜底；JSONL 后端未接图谱）；
  旧表缺列、多余列或重复键时保留旧表并降级，需要人工核对后再迁移；真机旧档升级仍建议先备份。
- 事件阶段链没有做当前版本号交叉核对（内核改口/撤回时会删成员）；若旧库残留过期成员行，
  界面只按视图内容展示。
- 新格式严格归属需要内核重连后产生的新日志；旧日志或未升级内核只有旧格式，仍按可见记忆
  降级并明确标注；跨角色历史不会补写归属字段。
- 时间线已在新格式日志里落盘逐条权重、召回通道、融合分、逐通道 `rank` / `raw` / `rrf`、
  五因子与六因子/注入分；旧日志或未升级内核的记录仍只有注入块/来源表/署名/字数/未装入
  原因（上一版仅有权重/通道/融合分），界面明确标注「旧日志没有逐条打分/路径明细」。
  仍未落盘：命中强度 `strength`、四级渲染档位（F/S/H/T）与 `forget_score` 读数、各召回
  通道的运行状态与耗时，以及冷却/情绪/语境的真实来源（当前实现按缺省值 1 处理）；这些
  仍只在内存诊断报告与插件内部。
- 旧版真实用户库（缺少新版视图列）只通过旧视图夹具验证降级；真机旧档升级仍建议先备份。
