# 引擎级决策记录

手册把几处口径标成 `需决策`（docx 讨论稿与 zip 设计稿都没定死）。这个文件记录**实际选了哪个**、
为什么，以及可复算的验证方式——目的是让"当时为什么这么定"可追溯，而不是散在提交信息里。

每条都满足两个条件：**能在本仓复算**（跑得出来）、**能改回去**（是一个配置项或一个常量，不是一个散落的魔法数）。

---

## D-1 记忆衰减：S 不动，宏观清晰度另立一条（手册 §8）

**手册原文**：docx 22 条第 8 条「记忆衰减：前 7 天维持原值、第 42 天剩一半」，状态标 `需决策`
（「方案为曲线设计讨论，需先定稿公式再改 `memory-pool` 半衰期」）。

### 撞车在哪里

仓库里已经有一条衰减公式，来自手册 §2.4，且 11 类基线被明文规定「一个都不许改」：

```
S(小时) = baseHours × (0.45 + salience/100 × 1.25) × (1 + arousal × 0.65) × 通道系数 × 提及 × 命中
```

`baseHours` 从 `watch` 2 小时到 `self` 20000 小时，跨 4 个数量级。若把「42 天半」硬塞进 `S`：

- `daily` 的 3 小时基线得改成约 1008 小时才能满足「42 天半」，那张 11 类基线表当场作废；
- `watch` 与 `self` 之间 4 个数量级的差别被抹平——「她昨天看了个片」与「她说过的关于自己的事」
  会变得一样长寿；
- `FLOOR_WEIGHT`、`fadeHours()`、归档窗口、审计面板全部要跟着重标。

### 定稿

**两条曲线并存，各自回答一个不同的问题**（这也是 `stability.js` 文件头第 2 条早就写下的取舍）：
「两个问题，两个闸，不能压成一个」。

| 问题 | 由谁回答 | 尺度 | 冻结 |
| --- | --- | --- | --- |
| 这条记忆在她心里还亮不亮 | `strengthAt()` / `S` | 小时级（2–20000h） | 无 |
| 原话还清不清晰 | **`memoryClarityAt()`**（本轮新增） | 天级 | 前 7 天原值，7+35=42 天剩一半 |

```js
memoryClarityAt(ageHours):
  ageDays = ageHours / 24
  return ageDays <= 7 ? 1 : 0.5 ** ((ageDays - 7) / 35)
```

曲线**故意不光滑**：7 天处一阶导从 0 跳到 −ln2/35。体感上「昨天说的」和「上个月说的」本来就是台阶，
做成平滑曲线只会让 8 天与 30 天看着差不多。

`clarity` 按**发生时刻**（`createdAt`）算，不按「上次被带出」（`lastSeenAt`）算：后者会让
「反复回忆」把清晰度刷满，而用户抱怨的恰恰是「你记错了当时的细节」。

### 验证

`node tool/check_memory_revise_sync.mjs` 里锁着 9 条断言（曲线本身 + 视图字段）：

- 7 天整仍是 1；42 天整恰好 0.5；20 天 > 30 天 > 42 天（单调）；
- `strengthOf()` 真的返回 `clarity`，50 天前的记忆落在 (0.3, 0.6)。

最后一条是刻意加的：本仓出过一次「公式写好了但零调用方」（判重插件的 `propose`/`settle`
全仓无调用方），只测纯函数等于在证明一个没人用的函数是对的。

### 怎么改回去

改 `RECALL_FREEZE_DAYS` / `RECALL_HALF_DAYS` 两个常量即可（`stability.js`），
`S` 那套公式一行都不用动。

---

## D-2 三通道：由类别推，不由调用方各自决定（手册 §1）

**手册原文**：「地址按事实、失望按感受」。状态 `部分`。

### 定稿

通道映射只有一份（`stability.js` 的 `CHANNEL_BY_CATEGORY`）：

| 通道 | 类别 | 理由 |
| --- | --- | --- |
| `fact` | `place` `person` `promise` | 地址、人名、答应过的事——硬信息，失效可观测 |
| `affect` | `feeling` | 感受与情绪，衰减最慢 |
| `gist` | `watch` `daily` `food` `event` `study` `self` | 概要与经历 |
| 不映射 | `misc` | 判不出来就该交给 `defaultChannel`，硬给一个值等于把配置项变成摆设 |

取值顺序：**调用方显式给的 > 类别推出来的 > `defaultChannel`**。

### 为什么不许各写入口自己判

通道决定归一化锚点（`fact` 4 天 / `gist` 12 天 / `affect` 180 天）。谁决定通道，谁就实际决定了
「这条记忆衰减多快」。同一条「她怕黑」从聊天进来是 `affect`、从导入进来是 `gist`，寿命差 15 倍，
而库里看不出来——两行的 `channel` 都写着合法值。

### 存量脏值

`backfill()` 会把非法 `channel` 按类别归一。实测真实库（`~/.ondra/user/ondra.db`）里躺着一条
`channel='desktop'`——旧写入口把后端名当通道写进去了。读侧会静默回落成 `default-channel`，
所以功能上没炸，但按 channel 统计的视图从此多一档「desktop」，没人知道那是什么。

---

## D-3 批量提炼：先入队，再判闸（手册 §5）

### 定稿

`ondra-memory-intake` 的 `flush()` 里，**每一轮先入队，再用闸决定"现在跑还是回头跑"**：

- 队列长度 ≥ `batchSize`（默认 12）→ 立即提炼，整批并作一次请求；
- 距上一轮 ≥ `idleMinutes`（默认 20 分钟）→ 立即提炼，把积压一起送走；
- 否则只落原文，返回 `reason: 'batched'`。

关掉批量的退路：`batchSize <= 1` 或 `idleMinutes <= 0`（行为与改动前逐字相同）。

### 顺序为什么不能反

先判闸再入队，被判定「先攒着」的那一轮就再也不会被提炼：原文进了 `memory_raw`，
事实永远抽不出来。症状与「她记不住」一模一样，而日志只会说「本轮跳过」——
这类失效最难查，因为每一环都"正常"。

### 重启补齐

队列落盘 `~/.ondra/user/extract-queue.json`（写临时文件再 rename，原子替换）。
没有路径服务时退化成内存队列并 warn——和 `proactive-reason` 的冷却表同一口径：
落不了盘要说得出来，不能假装「反正重启也就丢了」。

### 验证

`node tool/check_intake_batch.mjs`（20 项）：攒着 / 攒满 / 安静期 / 关批量退回每轮 /
批量请求的 `turnId` 取首轮、`rawId` 取末轮 / 原文先落盘 / 无路径服务必须 warn。

---

## D-4 阈值不随聊天次数漂移（手册 §13）

**手册原文**：docx 22 条第 13 条「人格演化：阈值不按聊天次数漂移」，状态 `需决策`
（「方案明确反对阈值漂移，属设计取舍，不改代码」）。§0★.4 的迁移表补了来源：
M13 人格成长 / M9 关系 / 11 章审查 §03 / 产品决策。

### 现状（改之前）

`persona-evolve` 里真有一条漂移公式，而且**接在提词路径上**：

```text
生效阈值 = 基线 × (1 + 0.6 × min(1, 聊天次数 / 5000))     // 最多 +60%
```

`thresholdOf()` 每一轮都被调用，`noteInteraction()` 每轮把次数 +1。也就是说：
**处得越久，同一句话越难让她满意**。

### 为什么这算 bug 不算特性

想表达的是「越熟越难被取悦」——一种关系深度的抽象。实际体感是冷暴力：

- 同样的输入、同样的基线，输出随「聊了多少次」单调变差；
- 界面上的基线数字是对的，用户**拿不到任何证据**说明阈值在涨；
- 唯一确定的变化方向是「她越来越不领情」，而人设文本里没有任何一句支持这件事。

关系变深应该体现为「更懂你」，不是「更难哄」。

### 定稿

出厂 `persona-evolve` 段新增 `threshold-drift: false` → `thresholdOf()` 恒等于基线。
漂移公式**保留但不进默认路径**（`effectiveThreshold(base, n, allowDrift=false)`），
打开开关可与旧行为逐字对拍。解释文案同步分支：不漂移时明说「不随聊天次数变」，
不会出现「数字不动、解释还说它要涨」。

启动日志也跟着分支：不漂移时不再打印「阈值系数 ××(饱和点 5000，斜率 0.6)」——
那行日志会让人以为是它在涨。

### 验证

`node tool/check_threshold_no_drift.mjs`（26 项）：

- 0 / 1 / 100 / 4999 / 5000 / 20000 / 1e6 次，阈值全部等于基线；
- 次数为 NaN、负数、基线为 NaN 时都不产出 NaN；
- 显式打开时 5000 次 = 1.6 倍、1e6 次仍封顶 1.6（旧行为可复现）；
- 配置层：默认 false、非法值回退 false；
- 服务层：记满 5000 次互动后 `thresholdOf()` 与解释里的 factor/rise 一个数都不动。

### 怎么改回去

配置里把 `persona-evolve` 段的 `threshold-drift` 设为 true。

---

## D-5 体力消耗的单位换算（手册 §16 / §6.8.3）

**手册原文**：docx 22 条第 16 条「体力消耗：聊二十轮扣几次」，状态 `待验证`，
理由「方案自述『还没有证据说明按每轮 0.6 扣』，需先实测」。

### 冲突在哪里

两处数字看着差 100 倍，其实是同一件事：

| 出处 | 写法 | 单位 |
| --- | --- | --- |
| 手册 §6.8.3 行为表 | 聊一轮 `0.006`、上网 `0.008`、读书 `0.004`、画图 `0.012` | **满值 1.0** 的比例 |
| docx 第 16 条 | 「按每轮 0.6 扣」 | **面板 0–100 点** |
| 手册 §6.8.3 同段 | 「20 轮 ≈ 0.12」 | 满值 |

`0.006 满值 × 100 = 0.6 点`；`20 轮 × 0.6 点 = 12 点 = 0.12 满值`。
三句话说的是同一个数，只是混用两套单位，所以第 16 条才判「没有证据」。

### 定稿

面板与积分在 `life-rhythm` 里是 `0–100` 点，所以常量按**点**存：

```js
SPEND_COST = { chat: 0.6, browse: 0.8, read: 0.4, draw: 1.2 }   // 点
```

并在 `types.js` 的注释里写明三处等价关系，避免下一次再被当成两个数。

### 调用点

`ondra-dialogue` 的 `turn()` 里，**整轮提交之后**扣一次 `spend('chat')`：

- 放在提交分支内，不是流式开始前——模型报错、用户中断、正文为空的那几轮都不算「聊过」；
- 通过 `deps.life()` 取值函数现取（装配顺序不可靠，装载时可能还没注册）；
- `try/catch` 空着是刻意的：体力是装饰层，账本出问题不能把已经产出的正文吞掉。

### 顺带记一笔：恢复速率与手册不一致

手册 §6.8.3 写「白天 4%/小时、深夜 ×2.5」，`life-rhythm/energy.js` 现在是
`+0.2/min`（12 点/小时）与 `+1/min`。差 3 倍。**本轮不改**：它属于「她累不累」的整体体感，
改了要连同九闸与面板一起重标，而 §16 只问消耗。这条留给下一次遇到「恢复太快」的证据时一起处理。

### 验证

`node tool/check_stamina_spend.mjs`（17 项）：三种口径互相对齐、80 点起聊 20 轮剩 68、
夹紧不出负数不产 NaN、未知名目不扣、扣减发生在提交分支内且早于历史压缩、
能量关掉时不记账。

---

## D-6 关掉记忆仍能聊：能聊，但不能声称记住（手册 §20）

**手册原文**：docx 22 条第 20 条「插件开关：关掉记忆仍能聊」，状态 `需决策`
（「方案给出取舍（能聊但不能声称记住），属产品设计确认」）。

### 取舍

| 关掉记忆之后 | 应该 |
| --- | --- |
| 还能不能对话 | **能**。记忆是可插拔的能力，不是对话的前置条件 |
| 能不能说「我记得」 | **不能**。没有记忆却声称记得，是让她撒谎，而用户分辨不出 |
| 口径声明要不要留 | **留**。「不是查到的资料 / 不是我经历的」是解读口径，不是记忆内容 |

### 落地方式

不是新写一段逻辑，而是**钉住既有降级路径**：`prompt-inject` 的 `sources.core()` 等
全部返回 `undefined` 时，`render()` 只输出两条固定声明，不产任何段。

钉它的理由很实际：这条路径一旦被谁改成「没有记忆就抛错」或「没有记忆就编一段
占位记忆」，用户看到的现象完全一样——「她一个字都不回」或者「她记得一件没发生过的事」，
而日志里两种都不会报错。

### 验证

`node tool/check_memory_off_still_chats.mjs`（11 项）：

- 上游全 `undefined`：不抛、正文非空、**没有**「另有 N 条未展开」、**没有**「我记得」类字样、段落长度很短；
- 记忆插件在但库空：同上（不写条数、不声称记得）；
- `enable=false`：返回字符串而不是崩；
- 两条口径声明（「不是查到的资料」「不是我经历的」）在记忆全关时仍在。

---

## D-7 判重的验收方法：成对样例集，不靠「直接问她」（手册 §21）

**手册原文**：docx 22 条第 21 条「记忆判重：同义/异义的验收方法」，状态 `需决策`
（「方案建议『直接问空谷』做验收，非代码改动」）。

### 「直接问她」为什么不行

问她「你还记得我养了什么吗」测的是**她的表达**，不是判重的**裁决**：

- 误合并时她可能照样答对（主条里还留着关键词），也可能答错（召回不到）——两种都不稳定；
- 不可回归。改一行阈值之后没人会重新人机对话一遍，所以「判重有没有变差」永远没人知道。

### 定稿

验收方法 = **成对样例集 + 期望动作**，跑真实代码（`containmentOf` + `isSlotReplacement` + `judge`），
不经过模型、不写库、可逐条复算。样例集在 `tool/check_dedupe_pairs.mjs`。

### 这套样例集在第一次跑就抓到一个真缺陷

灰区（包含度 0.4–0.95）的默认出口是 `append`，而 `append` 的落库语义是**只加固旧条、不写库**：

```
旧条  我养了一只猫
新条  我养了一只三岁的橘猫，叫豆豆      包含度 0.80、新颖度 0.92
旧行为 append → 只加固「我养了一只猫」，名字与年龄再也没进库
```

用户此后再问「我的猫叫什么」，召回的是「我养了一只猫」，答不出来。

修法与第 5 步（全等线以上）**用同一套判据**：新颖度比例与绝对新增量同时满足才算复述，
否则灰区也判 `merge`。不新造阈值——全等线已经在用 `appendNovelty` / `appendNoveltyGrams`，
灰区没有理由用另一把尺子。

### 样例集覆盖

同义复述 / 同义补充 / 极性相反 / 换对象 / 取值替换（年龄）/ 无关话题 / 太短不判重 / 空正文。
每条都写清「为什么是这个答案」，改阈值时能一眼看出伤了谁。

### 验证

`node tool/check_dedupe_pairs.mjs`（11 项断言，8 对样例）+ 包含度对称性 + 同一对重复判定同结论。

---

## D-8 排练台词不算真约定（手册 §15）

**手册原文**：docx 22 条第 15 条「承诺识别：排练台词不算真约定」，状态 `部分`
（「本轮 `extract.js` 的问号/分句判定已与治理包对齐；上下文辨台词仍需模型侧配合」）。

### 误判代价不对称，所以判据宁窄

| 误判方向 | 后果 |
| --- | --- |
| 漏一条真承诺 | 她少催一次，用户过两天自己想起来。损失是「她好像没记住」 |
| 把台词当承诺 | 到了点她**以「你说好的」为由去催**，而用户从没答应过。这是编造一段关系 |

所以本地只认**能确定**的那部分：句子的对象是「一段要说出口的话」，不是「一件要发生的事」。

### 三档判据（任一命中即算排练）

1. **整句被引号包住**：`「明天我八点到」`——引述，不是自述；
2. **排练类提示词**：台词 / 对台词 / 预演 / 演练 / 排练 / 彩排 / 照着念 / 念一遍 / 练一遍 / 模拟一下 / 演示一遍；
3. **元话语**：`我准备这么说` / `我打算这样讲` / `我要这么写`。

### 刻意不写的判据

`如果` / `万一` / `比如说` —— 这些是承诺的**正常句式**（「如果明天不下雨，我就去接你」
是真约定）。拦掉会静默丢掉真承诺，而且是那种「她明明答应过却不提」的丢法。

同样不写成「出现引号就拦」：`我答应明天说「我到了」` 引号只包住一部分，整句仍是答应一件事。

### 还没解决的部分

「上下文辨台词」——同一句 `明天我八点到`，在这个人昨天说要排练主持稿时是台词，
在讨论接站时是约定。这需要看到上下文，本地正则拿不到。手册原本就注明
「仍需模型侧配合」，本轮不动它，但已把**本地能确定的部分**全部收口，
剩下不能确定的会以「抽出来了」的形式留下来（不是错，只是不确定）。

### 验证

`node tool/check_rehearsal_not_promise.mjs`（24 项）：5 条排练一律抽不出、
4 条真约定一条不少、部分引号不被误拦、疑问句排除仍生效、空值不抛。

---

## D-9 「关掉再打开还能续聊」的验收口径（手册 §22）

**手册原文**：docx 22 条第 22 条「插件与验收：换插件后能力不退化」，状态 `待验证`
（「需按『安装→关掉→再打开还能续聊』跑实测」）。

### 拆成三件事，只有第三件需要真跑库

| 环节 | 判据 | 证据 |
| --- | --- | --- |
| 关掉时不崩 | 记忆插件不在，对话照跑、注入侧不编记忆 | `check_memory_off_still_chats.mjs`（D-6） |
| 关掉时不写坏 | 不写库就不会写坏 | 不需要测 |
| **再打开还在** | 重启后事实能按 id 原样取回、还能继续写 | `check_restart_continues_chat.mjs` |

### 关键：必须用**文件**库，不能用 `:memory:`

内存库在「关掉」那一刻就消失了，恰好绕过要验证的东西——用 `:memory:` 测
「重启后还在」，无论实现对错都会通过。所以门禁落临时文件库，流程是：

```
openRepo() → 写 2 条事实 + 2 轮对话 → db.close() + 清引用（等价插件卸载）
          → openRepo() 同一个文件 → 按 id 取回 / 搜索 / 算强度 / 再写一轮
```

### 顺带钉住的四条

- 重启后 `ensure()` **不把已有库当新库重建**（否则数据会被「修复」掉）；
- 记忆强度重启后仍算得出（衰减只依赖 `createdAt`，不依赖进程内缓存）；
- 重启后还能写新的一轮（不是只读快照）；
- 库文件字节数 > 0（WAL 真的落盘了）。

### 一个写门禁时才发现的接口陷阱

`appendTurn` 需要 `turnId` 与 `role`，正文键是 `text` 不是 `content`；
`writeFact` 是**三个**参数 `(input, rawId, at)`——只传两个会把时刻塞进 `rawId`，
于是 `created_at` 为 null 撞上 NOT NULL。这两处在 `repository.js` 里都没有默认值兜底，
写门禁时必须照签名调用。

---

## D-10 G 窗口：五把锁各自钉一遍（手册 §10 / §6.7.1）

**手册原文**：docx 22 条第 10 条「上下文压缩：3+1 交接、临时对话隔离」，状态 `部分`
（「裁剪/摘要已有；3+1 交接的『按需翻旧记录』原稿仍搁置」）。

### 为什么现在做、为什么默认关

裁剪与摘要已经在跑，缺的是 3+1 里的 **+1：G 窗口**——她接不上话时能回头看一眼。
手册对它的定语是「若要做，必须带五把锁」，所以本轮落的是**带锁的窗口**，不是「搜索框」。

主锁默认 `false`。理由不是保守：压缩之后她只看得到摘要，回头翻到的旧记录没有当时的
语气与上下文，**旧话被当成新指令**是这条路唯一的严重失败模式。等真出现「接不上话」的
证据再打开，而不是先开着看看。

### 五把锁的落地

| 锁 | 实现 | 门禁断言 |
| --- | --- | --- |
| 主锁 | `settings.historyWindow` 默认 `false`；关着逐字回「这个窗口现在是关的」，不提示可以打开 | 返回 `closed`、0 条、无引导语、仍留审计 |
| 频率 | 内存计数：每小时 ≤3、每天 ≤12 | 第 4 次拦、跨小时恢复、一天不超过 12 且额度用得满 |
| 范围 | 白名单 `last` / `current`；`all` / `previous` / 空串一律 `bad-scope`；不接受 session 参数 | 5 个非法值全拒，两个合法值放行 |
| 内容 | 先 `redactSensitive()` 再截断（顺序反了会把掩码截掉一半）；每条 200 字、总量 6000 字 | 手机/身份证/邮箱/卡/密钥五类掩码 + 保留可辨识前缀 + 单条与总量截断 |
| 审计 | 每次调用留一行：时间 / 范围 / 条数 / 字数 / 结果，**被拒也留** | 三次调用三行、带时间与范围、被拒原因可见 |

**被拒也留审计**是刻意的：只在成功时记，日志会显示「她从来不翻旧账」，
而实际可能是「每小时被拒三次」——两种情况修法相反（一个说明不需要这功能，
一个说明频率锁太紧），日志分不开就等于没记。

### 两处诚实的退化

1. **`last` / `current` 不按会话切。** `memory_fact` 这一层没有稳定的会话切分
   （`session_id` 只落在事件表上），所以退化成「最近一段 / 更早一段」。
   她要解决的问题是「刚才那句话之前我们说到哪」，那个东西永远在最近一段之前，
   所以退化口径覆盖同一个需求，只是不声称自己按会话切。事实层一旦有会话切分，改两行即可。
2. **频率计数在内存。** 重启归零，最坏是重启后多翻几次；落盘会引入
   「写状态失败就整条链断」的新故障面。这条取舍写进代码注释，免得以后被当 bug 修掉。

### 还没接上的

`read_history` 的**模型侧工具入口**。本仓目前没有工具注册通道（工具白名单在 preset 里，
模型侧调用未实现），所以本轮落的是服务方法 `readHistory()` / `historyWindowState()`，
等工具通道落地后直接挂上去，五把锁不需要改。

### 验证

`node tool/check_history_window_locks.mjs`（36 项）：五把锁各测一遍 + 服务真的建了窗口
（不是「写好了零调用方」）+ 配置默认值是 `false`。

---

## D-11 群聊隔离：权限模型与回看路径一起做（手册 §17）

**手册原文**：docx 22 条第 17 条「群聊隔离：甲群日记不进乙群」，状态 `已完成（读写两侧、群级权限、bot-core 通道桥接、群窗口向量/再认/固定回忆与承诺/待办隔离；成员级未做）`
（默认注入面继续排除 `group`；读取侧群窗口回看重建与「谁能看」的权限模型、写入侧群会话事实的 `group:<id>` 落库、bot-core/ondra-dialogue 通道对话的读写桥接，以及群窗口下向量/recognition/humanlike 与承诺/待办提醒隔离均已接上，剩余边界见下）。

### 两半必须一起做

- 只做回看不做权限 → 甲群能读到乙群的日记；
- 只做权限不做回看 → 群会话里她连自己群的事都想不起来。

### 四档 scope

| scope | 谁写的 | 谁能看 |
| --- | --- | --- |
| `owner` | 用户私下说给她 | 非群窗口 |
| `private` | 一对一会话 | 非群窗口 |
| `public` | 公开信息 | 任何窗口 |
| `group:<id>` | 某个群 | **只有同一个群** |

默认注入面继续是 `private / owner / public` 三档（§6.7.4 原文），
群窗口是「三档 + 本群」。

### 三条容易被写漏的地方

1. **`group:` 后面空着不能当万能 key。** 声明了群窗口却没给 id 时退回默认三档，
   否则一个空 id 能匹配所有群；写入侧遇到同样情况必须拒绝，而不是把群内容落成
   `private`（`private` 在所有群窗口可见）或落成空群 `group`。
2. **scope 必须进查询条件，不能「拉全量再过滤」。** 后者任何一处过滤写漏都会漏内容，
   而且漏的时候没有任何报错。所以 `loadCorpus(windowScope)` 直接把白名单传给 `listFacts`。
3. **索引缓存的键必须带 scope。** 甲群与乙群的语料条数可能一样多，只按条数做键会让
   乙群复用甲群的索引——症状是「在乙群提起甲群的事」，只在条数恰好相同时出现，
   是最难复现的那一类。

### 一个刻意的取舍

`private` / `owner` 记忆在**群窗口里仍然可见**：她记得「你」这个人，这是陪伴体的前提；
隔离的是**群的记忆**，不是「对你的记忆」。如果反过来，用户会在群里遇到一个完全不认识自己的她。

### 第十七轮落地：读取侧真实链路与接线

**会话如何标识窗口**（以代码为准）：

- `ondra-bot-core` 的 `threadKeyOf()` 把入站事件归一成
  `<platform>:<botId>:<chatType>:<chatId>[#<senderId>]`；群聊的群 id 是 `chatId`，
  `#senderId` 只用于同群不同人的线程隔离，**不是**群 id，也不参与可见范围。
- 宿主会话把窗口元数据放在 `context.agent?.session`（或 `context.session`）及其
  `metadata` / `meta` / `header` / `options` / `chat` / `group` 里；可识别
  `threadKey`、`chatType`+`chatId`、`groupId`、显式 `scope`。
- `ondra-prompt-inject` 新增 `lib/scope.js`（`memory-recall/lib/scope-model.js` 的
  结构对位镜像，§18.5 不跨插件 import）：`windowScopeOf(context)` 解析出窗口 scope
  （群聊 `group:<群id>`；私聊 `private`；桌面/未知 `undefined` 即默认三档）。
  空/坏群 id、冲突元数据（例如私聊却声明 `group:A`）一律退回默认三档，绝不拿 sender 顶包。
- `prompt-inject/lib/index.js` 的 `textForPrompt()` 把 `scope` 放进请求，经
  `inject-dedupe.begin()`（透传 `request.scope`）或直接 `Injection.render()` 进入装箱；
  `blocks.js` 把 `scope` 传给 `recall.search()`，并把 `visibleScopes(windowScope)` 交给
  `core.listFacts()` / `dueForResurfacing()`，不硬编码三档、不拉全量再过滤。
- `prompt-inject/lib/service.js` 用 `recordVisible(row, windowScope)` 取代旧的
  `row.scope === 'group'` 一刀切；`memory_fact` 的核心行形状是 `scope='group'` +
  `scopeGroup='<id>'`，由 `recordScopeOf()` 折算；缺群号的老群记录返回 `'group'`
  （不可见，不按 public 漏出）。隐藏条目写进 `plan.hidden` 与 `scope-hidden` 降级说明并计数。
- `memory-recall/lib/service.js` 的 `evaluate()` 读取 `request.scope`，`loadCorpus(windowScope)`
  直接把 `[...visibleScopes(windowScope)]` 放进 `listFacts({ scopes })`；`ensureIndex()` 的
  缓存键来自 `corpusKeyOf(windowScope)`（甲群/乙群不互相复用）；`lookupIndex()` 复用同一份
  按窗口读出的语料，不另建跨群索引。`memory-core` 的 `dueForResurfacing()` 也支持
  `options.scopes` 走同一套 SQL scope 条件（含 `scope_group`）。

### 第十八轮落地：写入侧 scope 落库

**写入链路结论（以代码为准）**：

- `memory-intake` 的自动入口只有宿主 `session/event`（`user/message` / `assistant/message` /
  `turn/end`），另有手动 `ingest(turn)`；`session` 对象上的会话元数据（`threadKey` /
  `chatType`+`chatId` / `groupId` / 显式 `scope`，含 `metadata` / `meta` / `header` /
  `options` / `chat` / `group` 容器）就是窗口 scope 的来源。
- `ondra-bot-core` 的群聊在 `#turn()` 里调用 `ondra-dialogue` 服务并取回复投递；
  bot-core 与 dialogue 都不发射 `session/event`。第十八轮当时还没有调用 `memory-intake`，
  因此当时 bot-core 群聊不会进入记忆写入（该缺口已在第十九轮补上，见下）。
  第十八轮接通的是「已经进入 intake 的会话」的写入侧：任何带上述元数据的 `session/event`
  或 `ingest(turn)` 都会按窗口 scope 落库。
- `memory-extract/lib/service.js` 的 `core.addFact({...})` 原先不传 scope/scopeGroup，
  落库默认 `private`；`memory-intake` 组请求时也不带 scope/groupId，群会话事实无法归属本群。

**`addFact` 入参口径（`memory-core/lib/repository.js`）**：

- `scope`：显式四档 `group / private / public / owner` 生效；`group:<id>` 归一成粗档
  `group`；其余走 `derivedScope`（`chatId`/`meta.chatId` 的 `group:` → group、`private:` →
  private、`qzone` → public、空 `chatId` 按 `source` 派生），最终默认 `private`。
- `scopeGroup` / `scope_group`：显式群 id（去空白）；也可由 `chatId`/`meta.chatId` 的
  `group:<id>` 或 `scope='group:<id>'` 派生。多处同时给出且不一致时落 `''`（不猜归属）；
  空白/缺失也落 `''`。`scope_group` 只在最终 `scope='group'` 时落库，非群记录恒为 `''`。
- 数据库默认值仍是 `scope='private'`、`scope_group=''`；旧库缺列由内核 `ensure()` 补列。

**接线**：

- `memory-intake` 新增 `lib/scope.js`（`prompt-inject/lib/scope.js` 的结构对位镜像，§18.5 不跨插件
  import）：`windowScopeOf()` 与读取侧逐项同口径，`scopeDecisionOf()` 额外区分「群意图但 id
  缺失/非法/冲突」。解析结果写入队列条目（重启后保留）、按 scope 分区批次（甲群/乙群/私聊
  不混批），提炼请求带 `scope`（`group:<群id>` 或 `private`）与 `groupId`；判重落库与失败
  补写都保留同一组 scope 字段。
- `memory-extract` 在 `allowGroup=false`（默认）时仍按 `group-chatter` 拒绝群聊提炼（准入
  红线，不收群友闲聊）；`allowGroup=true` 时对合法群 id 写 `scope='group'` +
  `scopeGroup=<群id>`，对缺失/非法/冲突群 id 按 `group-scope-invalid` 拒绝写入（不落
  `private`、不落空群 `group`）；非群会话仍落 `private`。`propose()` 返回的事实带
  `scope`/`scopeGroup` 供判重落库透传，`recheck()` 保留队列里的事实 scope。
- `memory-dedupe` 的 `write()` 把 `scope`/`scopeGroup` 透传给 `addFact()`，`sameKind()` 按
  `scope + scopeGroup` 精确区分群（甲群与乙群同文不合并）；`memory-prospective.remember()`
  接收并透传 scope，判重按 scope 区分；`memory-intake` 在群聊默认不采集承诺/待办，允许提炼
  时承诺事实继承 `group:<群id>`。事件成员归属只关联事实 id，随事实 scope 生效。
- 读取侧白名单与写入侧口径对齐：群 A 窗口看得到本群落库的 `group:A` 事实、看不到 `group:B`；
  非群/桌面窗口看不到任何群事实；缺群号写入对任何窗口不可见。

### 第十九轮落地：bot-core / dialogue 通道对话接入记忆读写

**链路结论（以代码为准）**：

- 外部通道入站经 `ondra-bot-core` 的 `#turn()` 归一为 BotEvent（`threadKey` 形如
  `<platform>:<botId>:<chatType>:<chatId>[#<senderId>]`），再调 `ondra-dialogue` 的
  `turn({ conversationId, threadKey, platform, messageId, sender, kind, at, raw, ... })`；
  bot-core 用 `sha256(threadKey)` 生成稳定会话编号 `bot-<60位hex>` 并先 `begin()`。
  dialogue 每轮经 `buildMessages()` 拼「冻结前缀 + 历史 + 易变段 tail + 本轮输入」，
  成功收尾（`stop === 'stop' || stop === 'length'`）才把 user/assistant 成对提交历史；
  失败、中止、空流走作废分支。
- 宿主桌面会话走 SDK 回合（`watchDesktopTurns`），**不经过 `Dialogue.turn()`**；
  prompt-inject 与 memory-intake 原本只接在宿主 `session/event` 与 `systemPrompt` 上，
  因此通道对话既没有注入也没有写入。这就是本轮补的桥接。
- `prompt-inject` 的服务 `Injection.render(request)` / `plan(request)` 只读、`plan()` 永不抛；
  `lib/scope.js` 的 `windowScopeOf(context)` 能解析 bot-core `threadKey` 为
  `group:<chatId>`（群聊，sender 不参与）或 `private`（私聊/频道/默认三档），
  空/坏群 id 与冲突元数据退回默认三档。
- `memory-intake` 的 `ingest(turn, sinceLastTurn)` 是既有补录入入口：`scopeDecisionOf(turn)`
  从 turn 上的会话元数据解析窗口 scope（`threadKey` 可判群/私聊/非法群意图），
  写入原文/队列/提炼请求/判重与承诺时透传 scope；`memory-extract` 按 `allowGroup` 决定
  群聊是否提炼（默认 false 按 `group-chatter` 拒绝，非法群 id 按 `group-scope-invalid` 拒绝）。

**读取侧（通道对话注入记忆）**：

- `prompt-inject/lib/service.js` 的 `planInner()` 优先用显式 `request.scope` /
  `request.windowScope`；两者都未给时用本插件自己的 `windowScopeOf(request.context)` 解析。
  调用方不复制 scope 规则，也不硬编码三档。
- `ondra-dialogue` 的 `channelMemoryText(input, conversation)` 只在输入带非空 `threadKey`
  时工作（桌面/无通道元数据的回合完全不接入）：调用 `inject.render({ query: input.text,
  context: { threadKey, platform, messageId }, sessionId: conversation.id, personaId })`，
  `personaId` 与 prompt-inject 同口径取 `ondra-persona-core.resolveId()` 再退
  `ondra-persona-loader.active()?.id`（取不到传空串，注入账写 `-`）。
- 返回正文（非空时）作为易变段 `{ id: 'memory', text, order: 100 }` 与调用方原有
  `input.tail` 合并后走 `orderTails()` / `joinTails()` 进入 `buildMessages()`，
  位于历史之后、本轮输入之前；`conversation.system` 冻结前缀一个字节都不动。
  注入失败只记 warn 并跳过该段，不改变成功/失败/中止语义。
- 注入账：`inject.budget` 仍按新格式写 `session=<id> persona=<id>`。通道回合的 session
  标识是 dialogue 会话编号 `bot-<sha256(threadKey)[:60]>`（同一 threadKey 稳定、只含安全
  token，可被召回时间线解析器解析）；persona 是当前人设标识，取不到写 `-`。它与宿主
  桌面会话 id 形式不同：召回时间线按当前角色 + 当前会话严格归属，因此通道轮次归属到该
  通道会话，不会混进桌面会话（桌面界面当前没有通道会话视角，这是如实保留的边界）。

**写入侧（通道对话写入记忆）**：

- `ondra-dialogue` 在整轮提交分支内、历史提交与压缩之后调用
  `recordChannelTurn(input, conversation, collected)`；失败/中止/空流不进入该分支，不写入。
- 仅在 `input.threadKey` 非空且 `ondra-memory-intake` 提供 `ingest()` 时触发；
  `ingest(turn, sinceLastTurn)` 以 fire-and-forget 调用（不 await，同步/异步异常都只记
  warn），不阻塞回复帧。
- 交给 intake 的 turn 带：`turnId = <conversationId>#<messageId>`（无 messageId 时退
  `#turn-<turnSeq>`）、`at`、`lines`（用户原文 + 已提交助手正文，空行过滤）、
  `historyOwner: { personaId, sessionId: conversationId }`、`exchange: { personaId, sessionId,
  messageId }`（有 messageId 时）以及真实 `threadKey` / `platform` / `messageId` 元数据。
  scope 不在 dialogue 解析，交给 intake 的 `scopeDecisionOf` 按 `threadKey` 判成
  `group:<群id>` / `private` / 非法群意图。
- 同一轮不重复写入：dialogue 用 `recordedTurns`（上限 2048，按插入序淘汰）以
  `threadKey + messageId` 为键拦截重复提交；bot-core 入站幂等（`threadKey + messageId`）
  与 memory-core 原文 `messageId` 去重仍是前两道闸。
- 落库结果：群聊 `allowGroup=false`（默认）时 intake 交提炼后 extract 按 `group-chatter`
  拒绝（不落 `private`、不落空群 `group`，事实数为 0）；`allowGroup=true` 且群 id 合法时
  事实落 `scope='group'` + `scopeGroup=<群id>`；私聊落 `scope='private'` 且 `scopeGroup=''`。
  群窗口只读回本群 + 默认三档，跨群与私聊窗口看不到群事实（与读取侧白名单一致）。

**通道桥接的剩余边界（如实记录）**：

- 召回时间线按当前桌面会话严格过滤，通道会话 id（`bot-…`）与桌面会话 id 不同，桌面界面
  目前不展示通道轮次；需要在通道会话视角查看，暂未做。
- 成员级权限与 `private` 档内按私聊会话区分仍保持原缺口（向量/recognition/humanlike
  群窗口支持与承诺/待办 scope 隔离已在第二十轮补齐，见下）。

**成员权限边界（如实记录）**：`memory_fact` 没有成员/发送者列，所以没有实现
「同群内按成员可见」的成员级权限，也不假装实现了。安全默认是**群级 scope**：
同群成员共享本群 `group:<id>` 记忆，其他群/其他会话内容不进来；`private`/`owner`/`public`
在群窗口仍可见（刻意取舍）。`sender` 只保留在 bot-core 线程键里做线程隔离。

**仍未做（不藏）**：

- 成员级权限（`memory_fact` 无成员/发送者列）；同群内按成员可见未实现。
- `private` 档内部仍无法按私聊会话区分（见 D-15 的既有警告）。
- 通道会话的召回时间线视角：通道轮次的 `session` 标识是 `bot-<sha256(threadKey)[:60]>`，
  桌面召回时间线按当前桌面会话过滤时不会显示它们（不混入、也不误归属，但暂无通道视角）。
- 群窗口内的语境因子仍按粗档 `scope` 比较（不造成跨群泄漏，只影响同窗加权）。
- humanlike 固定回忆 `dice()` 服务接口已支持 `options.scope`，但仓内目前没有生产调用方
  （由宿主定时触发），接宿主定时器时须把窗口 scope 传进来。

### 第二十轮落地：群窗口通道一致性与承诺/待办隔离

**现状结论（先读代码）**：

- 向量入口是 `memory-recall/lib/external.js` 的 `probeVector()` → `memory-vector.search(text, options)`；
  recognition 入口是 `probeRecognition()` → `memory-recognition.search(text, options)`；
  固定回忆入口是 `memory-humanlike.dice(options)`，prompt-inject 块⑦调用 `ripple(seed, options)`。
  上一版 `probe*` 只传 `{limit}`，三个服务各自一刀切 `record.scope === 'group'` /
  `!== 'group'` 排除群记录，`vector_doc` 也没有 scope 列，群窗口在向量/再认/固定回忆通道
  永远看不到本群事实。
- 承诺/待办：`memory_promise` 与 `working_todo` 没有 scope 列；`memory-prospective.remember()`
  只把 scope 传给 `addFact`，`addTodo()` 忽略 scope；`dueForReminder`/`listOpen`/`listTodos`/
  `dueDeadlines`/`overdue`/`promiseOf`/`todoOf`/`statusForFact`/`completeByText` 不按窗口过滤；
  prompt-inject 块①与 `proactive-reason.collect()` 直接读全量，桌面默认窗口可能提醒群承诺/
  群待办；`v_promise_deadlines` 也会把群承诺暴露给桌面调度唤醒。群聊默认 `allowGroup=false`
  时 intake 的 `groupBlocked` 仍阻止采集承诺/待办（红线保持）。

**实现**：

- 四个新 scope 镜像（`memory-vector` / `memory-recognition` / `memory-humanlike` /
  `memory-prospective` 的 `lib/scope.js`）与 `memory-recall/lib/scope-model.js` 逐项一致，
  由 `tool/check_group_scope_channels.mjs` 对拍，不复制第二套规则。
- 向量：`DOC_TABLE_SPEC` 增加 `scope` / `scope_group`（旧库补列默认空串）；`sync()` 不再跳过
  群记录，缺群号旧群不进索引；`search()`/`hybridSearch()` 的 `options.scope` 按
  `recordVisible` 过滤（字面/混合/向量/IVF 路径；窗口过滤生效时 IVF 退化为按可见集暴力，
  保证 `limit` 在过滤后生效）；旧持久化行缺 scope 按既有口径降级为 public 并在日志与
  `stats().legacyScoped` 说明（旧索引同步时本就不含群记录，不会因此漏出群内容）。
- recognition：`collect(windowScope)` 把 `visibleScopes()` 放进 `listFacts({ scopes })` 并用
  `recordVisible` 复核；索引状态按 `corpusKeyOf(windowScope)` 分开缓存（甲群/乙群/默认不
  互相复用）；`search`/`recognize`/`indexBlock`/`explain` 都接受 `scope`，索引块与命中只来自
  当前窗口；`memory-core.countFacts()` 增加群白名单 SQL 计数支持；缺 scope 旧数据按 public
  降级，缺群号旧群任何窗口不可见，`explain` 说明「其他窗口不可见」。
- humanlike：`dice()` 建池、`cue()` 候选评估、`ripple()` 种子与扩散节点都按
  `recordVisible(record, windowScope)` 过滤；`scanRecords` 传 `{ scope }` 时同时把
  `visibleScopes()` 放进 `listFacts` 查询条件；prompt-inject 块⑦把 `windowScope` 传给
  `ripple()`。固定回忆 `dice()` 接口支持 `options.scope`（仓内暂无生产调用方，由宿主定时触发）。
- recall / prompt-inject：`evaluate()` 把 `windowScope` 放进 `probeVector`/`probeRecognition`
  的 `options.scope`，`external.js` 透传给 `source.search(text, { limit, scope })`；
  prompt-inject 块①的 `dueForReminder(at, windowScope)` 与承诺事实
  `statusForFact(record.id, at, windowScope)` 按窗口取。
- 承诺/待办：`memory_promise` 与 `working_todo` 增加 `scope`/`scope_group`（旧库
  `ensureTable` 补列默认空串 → 按既有口径降级为 public；旧行本属默认三档），
  `remember()`/`addTodo()` 归一写入 scope，群承诺/待办缺群 id 抛 `bad-argument` 显式拒绝
  （不落 private 也不落万能 group）；`review.js` 的 `sourceOf()` 按同 scope 核验承诺事实，
  `reviewContext`/`reviewPromises`/`respectReminderChoice` 透传窗口 scope，intake 的 batch
  `linked` 行带写入 scope；`listOpen`/`listTodos`/`dueForReminder`/`dueDeadlines`/`overdue`/
  `promiseOf`/`todoOf`/`statusForFact`/`completeByText`/`remindThen` 按窗口 scope 过滤
  （缺省 = 默认三档，不含群）；`v_promise_deadlines` 重建并排除 `scope='group'`；
  `proactive-reason.collect()` 透传 `input.windowScope`（桌面默认 undefined 即排除群）；
  intake 的查重/完成/提醒偏好路径带窗口 scope。群聊默认仍不采集承诺/待办
  （`allowGroup=false` 红线保持）。

**旧数据与降级口径**：`scope` 为空串的老记录按既有 `scope-model` 口径视为 public
（`memory_fact` 旧行由内核默认/迁移为 private，向量旧索引行同步时本就不含 group；承诺/待办
旧行本属默认三档），因此不会突然消失也不会跨群漏出；`scope='group'` 但缺群号的老记录折算为
不可见的 `group`，任何窗口都不返回，向量索引不收录；recognition 在旧内核忽略 `scopes` 条件时
仍用 `recordVisible` 兜底。

**剩余边界**：成员级权限（`memory_fact` 无成员/发送者列）；`private` 档内按私聊会话区分；
通道会话的召回时间线视角；群窗口语境因子仍按粗档 `scope` 比较（不影响隔离，只影响同窗加权）；
humanlike 固定回忆 `dice()` 接口支持 scope 但仓内暂无生产调用方。

### 验证

- `node tool/check_group_scope_isolation.mjs`（40 项）：默认面/群面白名单、空 id 退化、
  跨群不可见、私聊记忆在群窗口可见、老数据按 public、核心行 `scope+scopeGroup` 折算与
  缺群号不可见、缓存键三组互不相同、`loadCorpus('group:A')` 的查询条件真的带 `group:A`
  且不带 `group:B`、源码层不许退回硬编码三档，并核对 `lookupIndex` 复用窗口语料。
- `node tool/check_group_scope_sql.mjs`（20 项，真 SQLite）：真库写 `group:A`/`group:B`/
  `private`/`qzone`/缺群号旧群，验证跨群隔离、默认面排除群、`scope_group` 真落行、
  空 `group:` 不万能、缺群号旧记录任何窗口不可见，以及 `dueForResurfacing` 按 scope 查询。
- `node tool/check_group_scope_wiring.mjs`（50 项）：prompt-inject 的 scope 镜像与
  memory-recall `scope-model` 逐项对拍；bot-core `threadKey` / 宿主 session 元数据解析；
  同群不同 sender 同窗口、sender 不顶包、空/坏 id 与冲突降级；`Injection.render()` 按
  scope 白名单过滤、隐藏计数与降级说明、日志不泄露正文；源码接线与旧写法反证。
- `node tool/check_group_scope_write.mjs`（61 项）：intake / extract / prompt-inject 三处
  scope 解析逐项对拍与群意图非法识别；真 SQLite 写入契约（显式 `scopeGroup`、`chatId`、
  `group:<id>`、空白/冲突/非群落空串、跨群查询隔离）；`memory-extract` 运行时（`allowGroup=true`
  写 `group:<id>`、默认 `group-chatter` 拒绝、非法群 id `group-scope-invalid` 不落库、
  非群 private、`propose()` 带 scope、`dedupe.settle` 保留 scope）；承诺路径继承群 scope
  且跨群同文不合并；源码接线与负向反证（删掉 addFact 的 `...scopeFields` 判红、旧
  `scope==="group"` 准入写法已消失）。
- `node tool/check_group_scope_channels.mjs`（66 项，第二十轮）：vector / recognition /
  humanlike / prospective 四个 scope 镜像与 recall `scope-model` 逐项对拍；真 SQLite 验证向量
  索引含群记录但默认/群 A/群 B 查询隔离、持久化行带 `scope`/`scope_group`、重启后仍隔离；
  recognition 查询条件带 `scopes`、按窗口分键建索引、旧数据缺 scope 降级与缺群号不可见；
  humanlike 固定回忆/勾起/联想三路窗口过滤；承诺/待办表落 `scope`/`scope_group`、默认窗口与
  跨群不提醒/不显示、`v_promise_deadlines` 排除群约定；源码接线与负向反证（恢复旧的一刀切或
  漏传 scope 判红）。
- `node --test test/group_scope_channels_test.mjs`（5 个测试，第二十轮）：向量/再认/humanlike
  群窗口可见本群 + 默认三档、非群与跨群不可见、缓存/索引键带 scope、旧索引与旧表缺列降级；
  群承诺/待办默认窗口不提醒不显示、跨群不可见、缺群 id 拒绝、prompt-inject 块①与
  proactive-reason 收集隔离；recall 把窗口 scope 透传给向量/再认探测。
- `node --test test/group_scope_injection_test.mjs`（4 个测试）：用真实 `Injection.render()`
  + 真实 `MemoryRepository` / `RecallRepository`（内存 SQLite）跑端到端群窗口回看、
  跨群/默认窗口隔离、空/坏 id 降级、缓存键、去重透传与 `plan.hidden` 计数。
- `node --test test/group_scope_write_test.mjs`（6 个测试）：群会话事实落 `group:<id>`、
  非群落 private、群窗口回看端到端；`allowGroup=false` 拒绝且不落 private；群 id 缺失/
  非法/冲突保守降级；判重路径透传群 scope 且跨群不合并；群聊默认不采集承诺/待办、
  允许时承诺继承群 scope；`session/event` 路径从 session 元数据解析群窗口。
- `node --test test/channel_memory_bridge_test.mjs`（7 个测试，第十九轮）：用真实
  `BotCore` / `Dialogue` / `Injection` / `memory-intake` / `MemoryExtractor` /
  `MemoryRepository`（内存 SQLite）跑端到端：通道群聊读取本群记忆（不读别群、私聊窗口
  不读群、稳定前缀不变、注入账带 session/persona）；`allowGroup=true` 群聊落
  `group+scopeGroup`、私聊落 `private` 且群窗口/跨群/私聊读回一致；`allowGroup=false`
  拒绝提炼且不落 `private`；失败/中止轮次不写；同一轮不重复写入；无 threadKey 的桌面
  回合不接入通道记忆；bot-core 真实入站到 dialogue 闭环。
- `node tool/check_channel_memory_bridge.mjs`（33 项，第十九轮）：prompt-inject 从
  `request.context` 解析窗口 scope（显式 scope 优先、不泄露正文）；dialogue 通道注入
  并入 tail、写入在提交分支内、fire-and-forget、同轮去重与桌面隔离；端到端读写与
  `allowGroup` 红线；源码接线与反证（删掉 context 透传 / tail 并入 / 提交分支写入 /
  去重判断都会判红）。

---

## D-12 撤回后追问：答得出来，但不破墓碑红线（手册 §18）

**手册原文**：docx 22 条第 18 条「备份恢复：恢复旧备份后仍认昨天的撤回」，状态 `部分`
（撤回优先已落地；未做：撤回后追问）。

### 追问为什么必须有

撤回原语只做到「她收回了一句话」。用户问「你刚才撤回了什么」，如果她答不出来，
撤回就成了一种**用户看不见也问不到的隐形删除**——那比不撤回更糟：
用户会觉得她刚才明明说了什么，怎么现在什么都没有。

### 第一版走错了一次，记在这里

最省事的做法是：撤回时把正文写进墓碑（截 40 字），追问直接读。
写完门禁立刻红了——`check_memory_revise_sync.mjs` 有一条断言
「墓碑不含正文（撤回之后任何表都读不到那句话）」。

那条断言是对的。§6.3.6 的原文是「残文也是正文」，它管的是**所有删除**，
不只用户要求忘记。为了「追问答得漂亮」去破这条红线，等于用一个小需求
换掉一条红线——而且破掉之后没有任何报错。

### 定稿：摘要从 `memory_clue` 取

| 数据 | 用途 | 能不能读 |
| --- | --- | --- |
| `memory_tombstone` | 挡复活（hash + 原因 + `model_withdrawal`） | **仍无正文** |
| `memory_clue` | 正文压缩后唯一的回捞入口，设计上永不删 | 用来回答「撤回了什么」 |

`withdrawals(limit)` 返回 `{id, factId, summary, reason, at}`：`summary` 来自 clue
（可能是空串，那就只答时间与原因），`reason` 来自墓碑，按 `deleted_at` 倒序。

**它不进注入面**：只在被问到时读一次。允许它被 `loadCorpus()` 顺手拉进每轮提示词，
等于让撤回失效。

### 验证

`node tool/check_withdrawal_recall.mjs`（18 项）：撤回的查得到、用户删的不混入、
limit 夹紧、**查询无副作用**（表行数前后一致、被撤回条目仍是删除态）、
同一句话重写不绕过墓碑、墓碑仍然无正文、空库不抛。

---

## D-13 主动联系：本地收件记录是唯一送达真源（手册 §6.8.7 / M11）

**手册原文**：`M11 11-主动联系` 的 8 条合同，状态 `待实现`。核心一句：
「到点、能发、已写入聊天、系统显示横幅是**四个不同结果**，不许用其中一个证明另一个。」

### 落了哪一半

本轮落的是**送达真源 + 单投递者 + 事务结算 + 取消/未知/回复关联**；
没落的是宿主侧的定时器与真实通道（`proactive-gate` 本来就不装定时器，合同要求它不装）。

新增 `proactive-gate/lib/outbox.js` 与状态文件里的 `outbox` 数组：

| 合同条款 | 落点 |
| --- | --- |
| 本地收件记录是唯一送达真源 | `deliver()` 成功即写入条目，返回投递编号；此后一切按编号认 |
| 单投递者 | 键 = `personaId\|peerId\|itemId\|batchId`；同键已 `delivered` → `duplicate`，**不改计数** |
| 事务结算 | 收件条目与名额进同一次 `apply()`（一次 tmp+rename），不是两次写盘 |
| 应用外通知另记结果 | `notified` 与 `status` 分离：系统接受请求 ≠ 用户看见 |
| 未确认的送达 | `markUnknown()` 标未知；该键不算已投递，但也不自动重发 |
| 取消不删已投递 | `cancel()` 把状态改 `cancelled`，**记录仍在**，那句已说出口的话依然可被回答 |
| 用户回复按编号 | `replyTarget()` + `markReplied()`；十分钟内两条要求澄清 |

### 三处刻意的取舍

1. **`duplicate` 不动计数。** 动了会让「今天她说了两句」实际只有一句——用户看到的数字与真实条数错开，且没有任何报错。
2. **`keptDelivery` 恒为真，`bannerBlocked` 才是条件项。** 第一版把 `keptDelivery` 写成 `notified === 1`，等于说「没发通知就等于没投递」，正好把最常见的情况（取消了但话已说出口）判反。
3. **`markUnknown` 之后不自动重发。** 断网时请求可能到了也可能没到；重发一句她已经说过的话，比少发一句糟得多。是否重发由调用方按未知记录决定。

### 一个写作时发现的坑

同一状态的多个用例共用一份状态文件，会让「case ① 写进去的记录」出现在 case ③ 的断言里——
第一次跑就有 9 条因此变红。门禁改成每个用例一份独立文件，只有「重启后仍在」那条显式复用。

### 验证

`node tool/check_proactive_outbox.mjs`（38 项）：两名执行者只有一个写入、一次投递只写一次盘、
磁盘与内存一致、超长硬拒与静默（只拦 `active`）都不写收件、取消保留投递只拦横幅、
已通知的取消不再宣称拦住、未知可重新申领、回复关联与澄清、重启后仍在、键四段不可互相顶替。

---

## D-14 同步工具的方向必须反过来（2026-12-07 数据损失事故）

**事故**：`node tool/sync_plugin_profile.mjs` 被跑了一次。它把仓库
`plugin-profile/` 覆盖成 `~/.ondra/dsh/profiles/ondra` 里的旧副本：删掉 20 个文件
（含 `memory-recall/lib/history-window.js`、`memory-recall/lib/scope-model.js`、
`proactive-gate/lib/outbox.js` 与一批 `.d.ts`）、回退 9 份实现（`clock/time.js` 少 36 行、
`memory-extract/verify.js` 少 78 行）、把 `cordis.patch.yml` 与 README 改回旧版。
**全程没有任何报错**，输出只有一行「新增 3 变更 33 删除 20」。

第二轮更糟：给工具加保护时把 git 的 cwd 算错，`git status` 报 `not a git repository`，
保护函数 `catch` 里返回 `[]`（当成干净）→ 又覆盖了一次。

### 结论

1. **方向**：这个工具是「用运行时覆盖仓库」。仓库是权威，运行时是部署产物；
   仓库里有未提交工作时，这个方向一律是数据损失。所以目标脏时**默认拒绝**，
   要覆盖必须显式 `--force`。
2. **不确定按脏处理**：拿不到 git 状态时返回「有改动」，不返回空列表。
   「拿不到 = 干净」这条默认值本身就是事故的一半——它把工具故障翻译成了「可以继续」。
3. **门禁是唯一可靠的恢复规格**：`tool/` 不在同步范围内，38 道门禁把每条合同
   都钉成了断言。实现丢了不要紧，按门禁重写即可；**门禁丢了才是真的丢**。
   这也是为什么本轮所有重建都是「读门禁 → 重写 → 跑到绿」，而不是凭记忆恢复。
4. **动手前先备份**：`tar -czf /tmp/ondra-safety/plugin-profile-<ts>.tgz plugin-profile`。

### 顺带查出的真问题

`plugin-profile/package.json` 的 `x-ondra-snapshot` 记 79 包，磁盘上 83 个：
`ondra-diary`、`ondra-dream-scheduler`、`ondra-emotion`、`ondra-relationship` 四个包
在 `cordis.patch.yml` 里 `enable: true`，却不在种子清单里。
这正是手册 §6.9.10 交付条件 ④「无『装上了但没启用』的包」的反面——
**启用了但没装上**：干净安装后配置引用了四个不存在的包，表现为四个功能静默缺失。

**已修**：`x-ondra-snapshot.order` 补到 83 条、`packages` 同步为 83；
`tool/check_seed_manifest.mjs`（8 项）双向钉住清单↔磁盘、配置引用↔清单。
铺了但配置未引用的两个包（`desktop-bridge`、`store-memory`）有意为之：
前者是宿主桥、后者被 sqlite 实现替代，门禁只在报告里列出，不判失败。

---

## D-15 「门禁绿」不等于「真机通」：群隔离的假 core 陷阱

`check_group_scope_isolation.mjs` 24 项全绿（现 40 项）。它用假 core **记录** `query.scopes`，
断言群窗口把 `group:A` 传到了查询里。但真内核走的是另一条路：

- `memory-core/lib/repository.js` 的 `FACT_SCOPES` 只有四个粗档，
  `listFacts()` 用 `query.scopes.filter(v => FACT_SCOPES.includes(v))` 过滤 →
  `group:A` **被静默剔除**；
- `memory_fact` 没有群 id 列，`derivedScope('group:A')` 只归一成粗档 `'group'`；
- 所以甲群和乙群在库里根本无法区分。

含义：窗口算对了、参数传对了、用户看到的仍是别人的群聊，且**没有任何报错**。
这类缺口只有真库门禁能抓到，所以新增 `tool/check_group_scope_sql.mjs`：
用 `node:sqlite` 真文件库写 `group:A` / `group:B` / `private` / `qzone` 四类记忆，
按群查、看默认注入面、并直接读行确认群 id 落在库上。第一次跑即 5 项红，
把缺口从「文档里的一句话」变成了可复跑的失败。

### 定下的修法

`memory_fact` 加 `scope_group` 列；写入时从 `chatId` 或显式 `scopeGroup` 派生群 id；
`listFacts()` 把粗档与 `group:X` 拆成**两次 SQL 查询再按 id 合并去重**。
不能拉全量再后置过滤（违反「scope 进查询条件」），也不能把粗档和群 id 塞进同一个
`in`（两者互斥会得到空集）。`group:` 后为空直接忽略，空 id 不能是万能 key。
旧库里群 id 为空的历史记忆不进群窗口——无法证明属于本群就不给，不猜归属。

**验证**：`tool/check_group_scope_sql.mjs` 当前 20 项全绿（甲乙群互不可见、群窗口仍见
private/public、默认面不含群记忆、`scope_group` 真落行上、按群 id 单条件命中唯一行、
空 `group:` 不万能、缺群号旧记录任何窗口不可见、`dueForResurfacing` 按 scope 查询）；
旧库补列路径另测过：用旧 spec 建表后 `ensure()` 补回列、
无 duplicate/ensure-failed issue、补列后可正常写 `group:OLD`。

---

## D-16 第 17 章 P1/P2：先删后建、接口双轨、幂等清理

**P1 拆除（先删后建，顺序不能反）**：旧 provider 枚举与新结构是一对多映射
（旧 `gateway` 同时含 Magpie / LiteLLM / One API，旧 `local` 同时含 llama.cpp / Ollama）。
保留旧枚举就必须保留「一个 provider 属于两个分支」的歧义，最后落到 UI 让人选错。
所以先删净 Dart 模型 UI、`ondra-llama` 目录、三个对应测试与装配段，再建新入口。

**R-10 的限制**：`ondra-llm-gateway` 是 7 个消费者的模型来源。P1 **不删网关**，
P2 同批切换 7 个消费者后才删——先删会让记忆提炼/做梦/评估静默降级，日志没有错误。

**R-12 的清理必须幂等**：旧用户资料里 `# BEGIN ONDRA APP-MANAGED MODEL v1` 残留段
按**标记对**整段删除，不按行号；`stripManagedBlock()` 对无标记、残缺、倒序、多段都保持
原文不变，重复调用结果相同。仓库侧装配文件删段是同一函数的静态实例。

**手册接口与源码接口的真实冲突**：§17.5.2 写「与旧网关同名，7 个消费者零逻辑改动」，
列出 `complete(req,onDelta)`；但源码里消费者实际调用 `stream(request, trace)`
（chunk 有 `type:'text-delta'|'usage'|'finish'`）和 `complete(request)`
（返回 `{text, reasoning, usage, sourceId, attempts, finishKind}`）。
抉择：**新服务同时提供两套接口**，`resolve()` 分支对象保留旧 `sourceId` 语义。
只按手册写 `complete(req,onDelta)` 会让 7 个消费者全部拿到 undefined，而且不报错。

**服务键单点定义**：`check_services.py` 要求 owner 包 `lib/types.js` 有
`*_SERVICE_KEY = '<key>'` 字面并与 `lib/services.ts` 总表逐字一致。新包最初把键写在
`settings.js`，门禁报「owner 目录不存在」。修法是**把定义移到 types.js**，
settings.js 只从它转出别名——既满足门禁，又保持「字面量只出现一次」。

**残留清理**：切换后 `grep -rn "ondra-llm-gateway" plugin-profile lib` 必须为空。
四个 `cordis.patch.yml.bak.pilot-*` 历史备份里也含旧键，随 P2 一起删除——
它们是「装了但没人读」的死文件，保留只会让下次 grep 与升级路径出现假阳性。

## D-17 第 17 章 P2/P3：默认端口必须等于装配值、端点落盘、预热要真推理

**默认端口 = 装配值，不是「自动」**：手册 §17.5.1 写 `listenPort=0`（交给 port-picker），
但 Dart 侧 `llm-magpie.config.providers.magpie.baseURL` 是 `http://127.0.0.1:3425/v1`
的静态值。两者不一致时，开箱第一次聊天必然打到没人监听的端口，症状是「内核起来了、
插件装好了、模型就是不回」——日志里一句错误都没有。
抉择：`DEFAULT_LISTEN_PORT = EXTERNAL_PROBE_PORT = 3425`，`0` 仍表示自动。
自动的那条路径必须**落盘**（见下），否则等于把上面那个症状变成默认行为。

**端口由 Dart 先定，内核照着听**：内核自己用 port-picker 挑完再落盘，只能让
**下一次**启动读到——这一次的 `--patch` 在进程启动那一刻就定死了。用户看到的现象是
「第一次打开不能用，重启一次就好」。所以顺序反过来：

1. Dart 启动前 `pickMagpiePort()`：先试 bind `127.0.0.1:3425`，被占就让系统给一个空闲端口
   （用真实 bind 而不是 TCP 探活：探活只能说「有没有人在听」，说不出「我能不能听」）；
2. 端口 ≠ 3425 时写 `~/.ondra/magpie-endpoint.patch.yml`（只覆盖
   `llm-magpie.providers.magpie.baseURL`），作为**第二个** `--patch` 传下去
   （`runtime/macos-arm64/dsh/lib/bin.js` 明确把 `--patch` 做成可重复单值收集器）；
3. 同一个端口通过 `ONDRA_MAGPIE_PORT` 交给子进程，插件优先用它监听。

三处同源是硬要求。端口回到 3425 时必须**删掉**旧 patch：留着它会把请求一直打到旧端口，
而那个端口在下次启动时未必有人监听。插件侧仍会写 `~/.ondra/magpie-endpoint.json`
（tmp + rename、0600）作为排障现场，但 Dart **不读它来决定端口**——读它就等于回到
「用上一次的端口」那个坑。

**覆盖 patch 只写一项**：生成的 YAML 只覆盖 `llm-magpie.providers.magpie.baseURL`，
`api` / `models` / `apiKeyEnv` 全部沿用 profile。两处各写一半字段，下一次改 provider
就会出现「配置文件里看着对、实际跑的是另一套」。

**预热必须发一次真推理**：llama.cpp 的权重是**首次推理**时加载的，`/v1/models` 返回 200
只证明 HTTP 服务活着。所以 `warmUpMagpie()` 先 GET `/v1/models` 取真实模型 id（用户导入的
GGUF 决定名字，Dart 侧不硬编码），再 POST 一次 `max_tokens=1` 的补全，并读完响应体
（不读会把连接占住，主链复用时要等）。整个预热失败不抛：它只是提前加载，真正的模型
错误由会话主链如实报告。预热只在 `chatClient.connected` 时跑——内核没连上时端口上没人
监听，打了只会把状态机标成 `failed`，用户看到「预热失败」却不知道该怪谁。

**P3 的五个退出标准怎么测**：不联网、不真起进程，注入假 `ondra-process-host` /
假 `port-picker` / 假 `fetch`。其中两条容易漏：
① 端口复检要**不信** `pick()` 的一次性判断（`pick()` 说 8080 空闲而 `isFree(8080)` 说
占用时必须换下一个）；② 「先停进程再释放端口」只能断言**事件序列**
（`stop → release:8383`），分开断言「两个都调用过」等于没测顺序。
「二次崩」的第二个坑：内容改了但**长度不变**才走 sha256 分支，长度变了会先在尺寸检查
被拦下——只写一次篡改内容，sha256 那条分支根本没跑到。
