[简体中文](README.md) | [English](README.en.md)

# 空谷 Ondra

**让 AI 通过空谷变成你想见的任何人——逝去的亲人、见不到的人、任意虚拟角色，都能长期陪伴且数据只留本机；面向留守儿童、空巢老人等孤独人群，是孤独经济、陪伴经济与银发经济的最佳解决方案。**

多数「AI 陪伴」产品停留在「聊天框 + 一句人设提示词」：人设靠每轮重新描述，记忆靠把历史全塞进上下文，情绪靠形容词，三者都不可累积，换个会话就归零。空谷要做的不是再一个聊天机器人，而是让 AI 成为你想见的那个"人"——逝去的亲人、见不到的人、任意虚拟角色，并且这份关系会随相处不断生长，不因换会话而消失。

工程上，它把陪伴拆成**可分别工程化的机制**：情绪是带惯性的状态量，记忆是有链路的沉淀，上下文是有预算的装配；界面只读插件投影出来的状态，能力、页面、服务都由插件提供，情绪与记忆的实现可被第三方替换。所有数据留在本机——没有账号、没有后端、不上传任何隐私。

这份价值对留守儿童、空巢老人等孤独人群尤为直接：一个随相处越来越懂自己的陪伴者，数据却始终留在家里。这正是空谷对孤独经济、陪伴经济与银发经济给出的答案。

![Status](https://img.shields.io/badge/status-stable-2ea44f?style=flat-square)
[![Version](https://img.shields.io/badge/version-1.1.0-8957e5.svg?style=flat-square)](#)
[![GitHub license](https://img.shields.io/github/license/ntars/ondra?style=flat-square)](./LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-desktop-02569B.svg?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev/)
[![Local](https://img.shields.io/badge/data-local--only-2ea44f.svg?style=flat-square)](#)
[![Tests](https://img.shields.io/badge/tests-1071%20pass%20%2F%2064%20skip-2ea44f.svg?style=flat-square)](#)

---

## 一、项目名称与定位

**名称**：空谷 Ondra。应用名（窗口标题、Web 标题、关于页）写全名；界面里的品牌锁定只用短名「空谷」——侧栏仅 200 宽，全名会把菜单挤窄。

**一句话定位**：让 AI 通过空谷变成你想见的任何人——逝去的亲人、见不到的人、任意虚拟角色，都能长期陪伴且数据只留本机；面向留守儿童、空巢老人等孤独人群，是孤独经济、陪伴经济与银发经济的最佳解决方案。

**仓库描述**：`空谷 Ondra：让 AI 变成你想见的任何人——逝去的亲人、见不到的人或任意虚拟角色，长期陪伴且数据只留本机；面向留守儿童与空巢老人，孤独经济、陪伴经济与银发经济方案。 | Ondra: turn AI into anyone you long to see, with lasting companionship and all data kept on your own machine.`

**话题标签**（20 个，仅英文）： `affective-computing`、`ai-companion`、`ai-persona`、`companionship`、`dart`、`desktop-app`、`elderly-care`、`emotional-ai`、`emotion-model`、`flutter`、`llm`、`local-first`、`local-llm`、`long-term-memory`、`offline-ai`、`plugin-architecture`、`privacy-first`、`silver-economy`、`text-to-speech`、`typescript`

| 项 | 内容 |
|---|---|
| 版本 | 1.1.0（tag `1.1.0`） |
| 状态 | 已发布正式版；安装说明以本文「直接下载」与 Release 页面为准 |
| 平台 | macOS（`.dmg` / `.zip`）· Windows（安装包 / `.zip`，自带运行时）· Android（`.apk`）· dsh 插件（`dsh-ondra`）· 浏览器扩展（`Ondra-web`）· Web（可构建，受浏览器子进程限制） |
| 仓库 | <https://github.com/ntars/ondra> |
| 许可 | MIT |

**没有后端，也没有演示数据。** 清单里有几条插件就画几条；记忆、会话、备份、日志没有数据源时显示空态，不摆一组看起来像真的示例条目。

界面长什么样、每一页各做什么，见下面的 [界面速览](#界面速览)——十张图都是浅色模式下 Web 构建真实渲染出来的，一张都没修。

---

## 界面速览

下面每一张都是**浅色模式**下 Web 构建在 1440×900 视口里真实渲染出来的画面：无头 Chrome 直接出图，不拼贴、不修图。图里的对话、记忆、会话与备份是**截图专用的固定演示数据**（`?demo=1` 开关，默认关闭），不是任何人的真实数据；同一份代码装进桌面应用，这些位置就是 `~/.ondra` 里的真实读数。

三栏是这个界面的基本形状：左栏是目录与入口（200），中栏是当前这一项的内容（480 起，第一项是**聊天**），右栏是**状态面板**（280，锁死）——不论左栏选中哪一项、中栏显示什么页，右栏永远是「空谷现在怎么样」。右栏可以随时折叠，折叠后中栏自己变宽，左栏收起时左上角会出现一颗圆角按钮把它拉回来。

![聊天与状态面板：中栏是对话，右栏是 TA 的此刻](docs/images/ui-status.png)

**聊天与状态面板** —— 应用默认落地页。中栏是跟 TA 说话的地方（输入盒在底部，带用量条）；右栏从始至终是状态面板，不论左栏切到哪一项都不换：记忆条数、会话份数、备份份数、启用插件数，加一块生命体征（记忆沉淀率、情绪强度、上下文预算、备份新鲜度）与三路监测源（对话流 / 插件事件 / 系统事件）。没有数据源时这几格显示 `0` 与一句空态说明，不编数字；「内核装配：干净」是本次启动的降级项计数——接没接上内核，与选哪家模型是两件事。

![记忆星图：以神经元呈现的记忆点](docs/images/ui-memory.png)

**记忆星图** —— 记忆不是一个搜索框，而是一张以神经元呈现的图：节点是事实，连线是关联。选中节点后点「记忆链路」，可以只读地沿着「来源原话 → 当前事实 → 关联依据（关系/权重/命中） → 回想状态」查看，并点开相邻事实继续追。选中节点后点「记忆链路」还可看到该事实所属事件、阶段与同事件可见成员（可点击切换）；页头「召回时间线」按时间列出每轮实际选入/未装入的记忆、来自哪个注入块、未装入原因、逐条权重、逐通道 rank/raw/rrf 路径与五/六因子打分；新格式日志带会话/角色标识并按当前角色与会话严格归属，旧日志明确降级，点条目可跳回对应事实的链路。这一页只读投影视图，库打不开就照实说「读不到记忆库」，不画一组假节点。细节见 [`docs/memory-chain.md`](docs/memory-chain.md)。

![历史对话：已保存的会话列表](docs/images/ui-history.png)

**历史对话** —— 会话存档一眼可见：说过的话按会话落盘，每条带消息数与更新时间，点进去能回看原始对话。空列表就是空列表，文案直接告诉你「在中栏说第一句话，会话就会出现在这里」。

![插件扩展：按随包清单分组的插件列表](docs/images/ui-plugins.png)

**插件扩展** —— 空谷的能力边界就写在这一页里。18 项按来源分组（`cordis/` 宿主本体、`ondra-core/` UI 总层、本地模型、网页浏览、中栏对话、人设、记忆……），每项带版本、一句话职责与「随包声明」标记；哪些能关、哪些不能关，界面上说清楚，而不是藏在配置文件里。

![备份还原：本机快照、时间线与去重占用](docs/images/ui-backup.png)

**备份还原** —— 本机快照，不上传云端。时间线按天分组，存储条写出「实际占用 / 去重省下 / 原始大小」，自动备份按 12 / 24 / 48 份保留，超出的从最旧开始删；下面写清备份包含什么、不含什么（不含插件代码、内核装配层与密钥）。SQLite 用一致性副本，恢复要接入暂停内核的维护流程。

![导入导出：记忆、人设与偏好的四个出口](docs/images/ui-transfer.png)

**导入导出** —— 记忆、人设包、偏好、全部数据四条通道，进和出都是明文文件，位置自己挑。同一条记忆不会长出两份，写库前先自动存一份备份 JSON。

![使用教程：三分钟看完怎么用](docs/images/ui-guide.png)

**使用教程** —— 内置五节：三栏分别是什么、怎么开始一次对话、记忆怎么形成、插件决定 TA 能做什么、数据在谁手里。产品里能查到的事，不要求用户去翻文档。

![日志：对话日志，提炼链路逐行可查](docs/images/ui-log-dialog.png)

**对话日志** —— 每轮的模型思考、工具调用与提炼结果逐行落盘：这一轮收到几行、提炼返回什么、沉成了哪条事实、上下文装配用了几段多少 token。对话出问题时，先看这里，而不是猜。

![日志：插件日志，调用与超时](docs/images/ui-log-plugin.png)

**插件日志** —— 插件的每次请求、返回与超时都记一行，带插件名。哪一环慢、哪一环降级，一眼能看到，不用翻代码。

![日志：系统日志，启动与自检](docs/images/ui-log-system.png)

**系统日志** —— 宿主与运行时状态：内核启动装配了哪些插件、记忆库打开了没有、模型网关是否就绪、本次启动有没有降级项。启动自检通过时，这一页安静得像没发生什么——这正是它该有的样子。

---

## 二、项目简介

### 2.1 背景

多数「AI 陪伴」产品的形态是一个聊天框加一句人设提示词。人设靠每轮重新描述维持，记忆靠把历史对话全塞进上下文，情绪靠形容词。三者都不可累积，换个会话就归零。

### 2.2 要解决的问题

把陪伴拆成**可分别工程化的机制**：情绪是带惯性的状态量，记忆是有链路的沉淀，上下文是有预算的装配；并且让这些机制能被第三方以插件形式替换，而不是焊死在应用里。

### 2.3 核心思路

界面是运行时客户端，不是插件框架。插件体系只有一套（Cordis），界面与插件之间只有**投影**一层；每个页面只读投影出来的状态，不直接持有插件内部数据。

### 2.4 适用场景

- 需要在本地运行、数据不出机器的桌面陪伴类应用；
- 需要插件化架构、希望第三方能替换记忆或情绪实现的场景；
- 需要同一份插件代码在桌面与移动端复用。

### 2.5 不适用场景

- 需要多用户账号与云端同步：本项目数据全在本机，也没有账号体系；
- 需要开箱即用的公网服务：没有后端；
- 需要同时在手机后台运行多个角色。Android 同时只连接选中的角色。

### 2.6 优势与局限

| 优势 | 依据 |
|---|---|
| 插件即一切 | 能力、页面、服务都由插件提供，核心不可关闭但可替换实现 |
| 数据可验证地留在本机 | 默认走本机网关 `127.0.0.1:3425`，不填密钥、不联外网 |
| 备份内容寻址 | 第二份快照与第一份内容全同时新增 0 字节（本机实测） |
| 单一 UI 出口 | 页面不写死色值与字号，全部走 `lib/design/` |
| 诚实空态 | 零数据时说「情绪还没有第一次落定」，不说「等待数据源接入」 |

| 局限 | 影响范围 | 规避方式 |
|---|---|---|
| macOS 关闭沙箱 | 无法上架 Mac App Store | 直接分发 `.dmg`，README 与构建脚本均写明 |
| Web 端无子进程 | 中栏聊天无法连本机内核，如实报错 | 用桌面端体验完整功能 |
| 安卓本机内核 | 目前只随包提供 ARM64 的 Node 和原生模块 | ARM64 设备优先选择单架构安装包 |

---

## 三、核心功能

| 功能 | 触发条件 | 结果 |
|---|---|---|
| 三栏外壳 | 启动 | 左栏 200 导航 + 中栏 480 起页面（首项聊天）+ 右栏 280 状态面板，窗口内容 960×600 |
| 中栏对话 | 在输入盒发送消息 | 拉起 `dsh --profile ondra` 子进程，JSON-RPC over stdio，默认路由到本机网关 |
| 插件扩展页 | 打开「插件」 | 合并随包清单 18 条与装配层当前条目，可开关（改 YAML 注释，下次连内核生效） |
| 记忆星图 | 打开「记忆」 | 读 `~/.ondra/user/ondra.db` 的 `v_memory_active` / `v_link_all` / `v_event_members` 等只读视图，按 id 哈希确定性排布；「记忆链路」沿来源原话→事实→事件阶段/关联→回想只读展开；「召回时间线」读 `~/.ondra/logs/ondra-code.log` 的 `inject.*` 记账（新格式带 session/persona，旧格式按可见记忆降级） |
| 历史对话 | 打开「历史」 | 读内核会话库，标题取第一句用户消息，按最后活动倒序 |
| 备份与时间线 | 打开「备份」 | 内容寻址快照；时间线整窗接管，滚轮/↑↓ 穿梭、`⏎` 恢复、`esc` 退出 |
| 记忆导入导出 | 打开「导入导出」 | 导出 Markdown / JSON，导入真写库，id + 文本双重去重 |
| 状态面板 | 打开「状态」 | 三条体征、情绪两轴、三份日志、网关探活、内核装配体检 |
| 本地部署 | 插件页「本地模型」配置 | 校验 `llama-server` 运行时清单、导入本机 GGUF、起停进程、轮询 `/v1/models` 判定就绪 |
| 网页浏览 | 白名单内打开请求 | 系统 WKWebView 平台视图，左栏无入口 |
| 设置真写内核 | 拨任一设置开关 | 变化项写进 `~/.ondra/dsh/profiles/ondra/cordis.patch.yml` 对应插件的 `config` 块（kebab 字段），下次内核启动生效；`settings.json` 是历史形状，内核不读它 |
| 系统侧开关 | 开机自启 / 阻止睡眠 / 通知 | 分别动 launchd 登录项、`caffeinate` 进程、`osascript display notification` |
| [桌面角色切换](docs/desktop-personas.md) | 点聊天栏顶部的角色名 | 正在生成的回复会回到原会话。每个角色分别保留草稿、未读数和后台活动设置，最多启用 10 个角色 |
| Android 续聊 | 在聊天页切换角色 | 手机只连接最后选定的角色，切回时恢复该角色的会话 |
| [开发者模式](docs/developer-mode.md) | 在「关于空谷」中开启 | 在聊天和插件页面查看本轮诊断，默认关闭 |
| 连续发送 | 在「聊天节奏」选择立即、稍等 2 秒（默认）或耐心等 5 秒 | 消息逐条显示，继续输入可延长等待。只会一起提交已发送的消息，不会提交草稿 |
| 回复中继续聊天 | 直接发消息 | 角色说完后一起回复补充内容。手动停止会保留已显示的消息，期间的补充会等下次发送时一起处理 |
| 回复分条 | 在「聊天节奏」选择整条或最多 2 至 4 条 | 默认最多 3 条。超过上限的内容并入最后一条，可另选消息间隔和夜间显示速度 |
| 回车发送 | 输入框回车 | 开启时按回车发送，关闭时按回车换行。两种模式均可用 Ctrl 或 ⌘ 加回车发送 |

---

### 3.8 插件清单（两套侧，各自真实现）

### 4.0.1 界面侧（Flutter，`lib/plugins/`）

| 插件 | 功能 | 状态 |
|---|---|---|
| ondra-ui | 三栏外壳、注册表、引导挂载点 | ✓ |
| ondra-onboarding | 桌面首次启动分五步配置（称呼、人设、通道、API、权限），可从上次进度继续；自定义 API 可在引导内「测试连接」，自动来源会说明依赖本机 Magpie 网关并可检查连通性。手机欢迎页可直达模型设置 | ✓ |
| ondra-status | 状态面板：真读 ondra.db / 日志 / 端口探活 | ✓ |
| ondra-memory | 记忆星图：真读 memory_fact / memory_link / memory_event_member 视图，含只读记忆链路、事件阶段链与逐轮召回时间线 | ✓ |
| ondra-history | 历史对话 + 会话行点开只读详情 | ✓ |
| ondra-plugins | 插件管理：清单 18 项 + 装配层，开关真改 YAML | ✓ |
| ondra-backup | 备份还原：真文件 + 时间线 + 平台守卫 | ✓ |
| ondra-transfer | 导入导出：真文件 + sqlite，导出回读校验 | ✓ |
| ondra-guide | 使用教程（5 条问答） | ✓ |
| ondra-logs | 三类日志：真读 transport/ondra-code/window.log，档位接线 | ✓ |
| ondra-chat | 中栏聊天：附件真发内核、新建真换会话、离线常驻提示 + 重连 | ✓ |
| ondra-desktop-pet | 桌宠窗：原生独立窗口 + 六层立绘 / 离线姿态 / 系统 TTS | ✓ |
| ondra-developer | 开发者模式：本轮诊断、高级日志与运行细节（默认关闭） | ✓ |
| ondra-diary / dream-scheduler / aliases | 内核侧 TS：按天原文日记 / 梦境定时 / 键名对齐垫片 | ✓ |
| ondra-daily-life | 扩展插件：每日生活周课表 / 当天安排 / 自动补充（可关闭） | ✓ |
| ondra-settings | 4 类设置（通用 / 模型连接 / 人设设定 / 关于空谷）：模型 API 落 `magpie-user-api.patch.yml` 与 `.credentials.yaml`；人设选择落偏好 | ✓ |
| ondra-model | 模型网关（TS 运行时侧）：provider / model 解析、校验与默认模型；无 Dart 页面 | ✓ |
| ondra-store / runtime | TS 内核实现（src/），无 Dart UI | ✓ |
| ondra-beichen-api / browser / voice / channel / emotion / relationship / font / locale | 内核侧 TS 实现（src/），浏览器白名单已落盘 | ✓ |

**设置的落点**：真生效的位置是 `~/.ondra/dsh/profiles/ondra/cordis.patch.yml`
里各条目的 `config` 块（内核装配时传给 `apply(ctx, config)`）。设置页改动
写这里，下一次内核启动生效；`settings.json` 是历史形状，内核不读它。

### 4.0.2 内核侧（TS，运行在 `plugin-profile/` 的 `@ondra/*` 包）

插件包按「是否共用一份状态」分组（memory/emotion/persona/relationship/
channel/voice/model/store/runtime 等）；运行清单见 `lib/plugins/LAYOUT.md`。
chat 链路上游 `deepseek-official` 与 `magpie` 两条路由由装配层声明，无路由的
提供商在「设为默认」时被拦截并说明。

## 四、核心特性

### 5.1 插件即一切

界面不实现任何业务能力。`ondra-core/` 随包默认且不可关闭，`ondra-extensions/` 可开关，`ondra-custom/` 由用户自装；框架 `cordis/` 是宿主，不属于插件。

### 5.2 情绪是状态量，不是形容词

情绪带惯性：上一轮的状态会影响这一轮，而不是每轮重新描述一次。界面上两条轴显示的是落定后的值，零数据时显示「还没有第一次落定」。

### 5.3 记忆是链路，不是向量库

记忆从采集、提炼、判重、衰减、召回到注入是一条完整链路，每一环都是独立插件，可以单独替换或关闭。

### 5.4 上下文有预算

冻结前缀 + 增量注入 + 预算装箱：每轮重拼 system prompt 会让成本成倍上升，冻结前缀是成本敏感部分的解法。

### 5.5 备份内容寻址

`~/.ondra/backups` 下只有对象库与快照清单；相同内容只存一次，本机实测 32 个文件 / 437 KB，第二份快照新增 0 字节。

### 5.6 启动时序自愈

内核插件按「取不到依赖就转不可用」写，而 loader 是并发 apply。`ondra-boot-settle` 在依赖真正就绪后重启抢跑的插件；门禁脚本见 `tool/`。

---

## 五、设计细节与工程取舍

完整推演见 [docs/design-notes.md](docs/design-notes.md)，此处只留关键决定。

| 决定 | 理由 |
|---|---|
| 无系统标题栏，内容正好 960×600 | 三栏各有表头，再叠一条系统标题栏就成了两条；用 `frameRect(forContentRect:)` 换算外框，避免内容矮 32pt |
| 纸片圆角 12、四周让出 4px | 4px 是全部通透感的来源：纸与窗缘留缝，桌面从缝里透出来。纸必须实色，半透明会让缝与面糊成一片 |
| 右栏四态共用一条宽度轨道 | 收纳 / 展开 / 进沉浸 / 退沉浸可中途折返；收起后整栏仍留在树上，沉浸时状态面板接管整张纸。聊天搬进中栏后仍在底层常驻（功能页只是盖上来），所以草稿与滚动位置不会因为切页丢掉 |
| 默认走本机网关 magpie | 聊天不联外网；`apiKeyEnv` 必须有值，否则 pi-ai 的手工路由在凭据解析阶段直接失败 |
| 装配层开关改注释而非数据库 | 装配层是内核唯一入口，改动必须可回滚：写前留 `.bak`，先写临时文件再改名 |
| 恢复只覆盖不删除 | 「快照里没有」既可能是当时没这个文件，也可能不在备份范围；分不清就不删，且恢复前先存 `preRestore` 快照 |
| 字体随仓库分发 | 官方原版 MiSansVF.ttf（未改一字节）构建期打进包；不裁剪、不转格式；生僻字走回退链 |

---

## 六、技术栈与依赖清单

| 层 | 技术 | 版本约束 |
|---|---|---|
| 界面 | Flutter（桌面 + Web） | Dart SDK ^3.14.0 |
| 插件框架 | Cordis（`@deepseek-ai/cordis`） | 4.1.0，原样引入，MIT |
| 内核 | dsh（`@deepseek-ai/dsh`） | 随包运行时（Node 24.x + dsh + 插件 profile）；开发可全局安装，子进程 JSON-RPC over stdio |
| 插件源码 | TypeScript | 随 `~/.ondra/dsh/profiles/ondra` |
| 本地存储 | SQLite（经解析到的 `sqlite3` 命令行 `-json` 读取：`ONDRA_SQLITE3` → 随包运行时 → 平台常见位置 → PATH） | 不引入原生包 |
| 模型网关 | magpie（OpenAI 兼容） | `127.0.0.1:3425` |
| 测试 | `flutter test` | 1071 通过 / 64 跳过 |

完整第三方披露（含字体与图标）见 [THIRD-PARTY.md](THIRD-PARTY.md)。

---

## 七、安装与部署

### 8.1 环境要求

| 项 | 要求 | 用途 |
|---|---|---|
| Flutter | stable（Dart 3.14+） | 构建桌面、Android 与 Web |
| Xcode | 完整安装 | macOS 构建 |
| Node.js | 24.9+，发布构建使用 24.x | 安装 dsh 内核与插件 |
| llama.cpp | 可选，`brew install llama.cpp` | 本地模型部署 |

### 8.2 安装与运行

```sh
git clone https://github.com/ntars/ondra.git
cd Ondra && flutter pub get
flutter run -d macos
```

### 8.2.1 Android 与桌面共用主线

本节描述当前源码。已经发布的安装包以各版本发行说明为准。

Windows、macOS、Android 均使用仓库中的 Flutter 应用、`plugin-profile/` 与
[Release build](.github/workflows/release.yml) 指定的 `DSH_VERSION`。在 Actions 中
选择 **Release build → Run workflow → main**，将 `target_tag` 和 `notes_tag` 留空。
桌面、Android 和插件任务会检出触发时的同一提交。构建成功后在 Artifacts 的
`android` 中下载 APK。这次手动运行只生成构建产物。

普通分支提交只进行现有检查。推送数字开头的版本标签会走正式发布流程。
填写 `target_tag` 会重建并发布已有标签对应的版本。`notes_tag` 仅更新发行说明。

手机以聊天为首页。可在模型连接里配置兼容 OpenAI Chat Completions 的服务。
历史按角色和会话保存。导入人设、迁移资料和备份 ZIP 使用系统文件选择器。
备份恢复会先暂停对话并保存当前资料。手机端不提供桌面开机自启和 llama 本地模型。
需要 node-pty、koffi 或 sharp 等原生依赖的插件仍需对应的 Android 构建。

**Android 打包顺序**（Linux 构建机，具体命令见上述工作流的 `android` 任务）

1. 安装同一版本的 dsh，运行 `node tool/assemble_runtime.mjs --closure-only`。
2. 使用 NDK 运行 `bash tool/build_android_addons.sh build/android-addons`。
3. 安装工作流指定的 pyelftools，运行 `node tool/pack_android_kernel.mjs`。
   这一步重建 `jniLibs`。打包器只在 Android 临时副本里适配锁与会话写入。
   若升级内核后兼容检查失败，应核对新版本的写入语义。
4. 用同一 NDK 运行 `python3 tool/build_android_sqlite.py "$ANDROID_NDK_HOME"`，
   再构建 APK。使用 `apksigner verify` 和 `tool/verify_android_apk.py` 校验成品。
   APK 内核解压到应用私有目录，升级时按资源包 SHA-256 判断是否需要重新解压。

正式包名为 `cn.ntars.ai`。仓库通过 Actions secrets 提供签名，覆盖安装需要包名、
签名匹配且版本号允许升级。需要本地验收时，在装配好 Android 运行时后设置
`ORG_GRADLE_PROJECT_ondraPreview=true` 再构建，包名为 `cn.ntars.ai.mobilepreview`。
两个应用可以共存，数据相互独立。正式发布不设置此变量。

### 8.3 直接下载

三端安装包在 [Releases](https://github.com/ntars/ondra/releases/tag/1.1.0) 的 `1.1.0` 资产中，附 `SHA256SUMS.txt`：

| 平台 | 资产 | 说明 |
|---|---|---|
| macOS（Apple Silicon） | 以 Release 页列出的 `.dmg` / `.zip` 为准 | `.zip` 解压得到同一个 `.app` |
| Windows（x64） | 以 Release 页列出的安装包 / `.zip` 为准 | 安装包按向导安装；`.zip` 需整目录解压后运行 `ondra.exe`。导入导出 / 打开目录走系统文件面板 |
| Android | 以 Release 页列出的 `.apk` 为准 | 使用 ARM64 设备。`-universal` 还含其他架构的 Flutter 引擎，随包内核仅支持 ARM64 |

校验：下载 `SHA256SUMS.txt` 后执行 `shasum -a 256 -c SHA256SUMS.txt`。安装遇到系统拦截时按 Release 说明处理。

### 8.4 构建与分发

**先装配运行时，再打包。** 应用自带 Node 与内核，这两步不能省——只跑
`flutter build` 出来的包里没有任何运行时，装到别人机器上会连不上内核。

装配脚本是 `tool/assemble_runtime.mjs`（node 实现，macOS / Windows / Linux 同一份）。
`tool/assemble_runtime.sh` 只是转发。**必须在目标平台上跑**：node 二进制与
原生模块（node-pty / koffi）都是平台相关的，不能交叉产出。

```sh
# 1. 装配随包运行时 → runtime/<平台>-<架构>/
#    从本机已装的 node 与 @deepseek-ai/dsh 拷一份裁剪过的闭包，
#    连同 profile 种子，用真实握手自检。
node tool/assemble_runtime.mjs
# 产物内容约 180MB（node 108 + dsh 67 + profile 4.3；小文件多，磁盘占用约 198MB）
# Windows 另加 sqlite3.exe 4MB

# 2. macOS：构建 + 塞进 .app + 重签
tool/bundle_macos.sh
# → build/macos/Build/Products/Release/空谷 Ondra.app（约 245MB）
#   加 --sign "Developer ID Application: 你的名字 (TEAMID)" 可出可分发签名
```

#### 装配的输入是仓库里的 `plugin-profile/`

内核的插件树（`@ondra/*` 包）原本只存在于
`~/.ondra/dsh/profiles/ondra`，而那条目录是靠「在本机跑过一次应用、且
`~/Downloads/plugins` 里有插件源码」才有的。拿它当装配输入，等于让出包依赖
本机的偶然状态：CI runner 上永远没有，不同机器打出的包内容也各不相同。

所以装配默认读仓库内的 `plugin-profile/`。它是一份**构建输入快照**
（`package.json` + `cordis.patch.yml` + 插件包编译产物，6.0 MB / 655 个文件），
由 `tool/sync_plugin_profile.mjs` 从真实 profile 固化：

```sh
# 插件改了之后（先重新装进 ~/.ondra/dsh/profiles/ondra，再同步）
node tool/sync_plugin_profile.mjs
git diff --stat plugin-profile      # 先看包数量与装配结构的变化合理不合理
```

装配时会比对「快照」与「本机 profile」：不一致就警告并打出差异，但**打的是快照**
（这样本地与 CI 的包始终对应同一份提交）。要临时用本机那份：
`ONDRA_PROFILE_SRC=~/.ondra/dsh/profiles/ondra node tool/assemble_runtime.mjs`。

Windows 的运行时由 CMake 在 `flutter build windows --release` 期间拷进
`build\windows\x64\runner\Release\runtime\windows-x64\`（见
`windows/CMakeLists.txt`）。**缺了它构建会直接失败**，不是警告：Windows 上
不存在可退回的系统 dsh，少了这一份，装出来的应用双击后连不上内核。
确实只需要界面时，设环境变量 `ONDRA_ALLOW_NO_RUNTIME=1` 跳过（`flutter build`
不转发自定义 `-D` 给 CMake，所以走环境变量）。Windows 没有系统
`sqlite3`，装配脚本会从 sqlite.org 取官方 `sqlite3.exe`（SHA3-256 校验）；
内网环境可用 `ONDRA_SQLITE3_BIN` 指向本机副本，或 `ONDRA_SKIP_SQLITE=1` 跳过。

`runtime/` 不进版本库（见 `.gitignore`）：它是二进制，而且必须与本机内核
同版本，提交进去会让「打进包的内核」和「测试过的内核」悄悄分叉。
`plugin-profile/` 相反，**必须提交**——它是文本与小型编译产物，正是为了让
装配在任何机器上可重现。

```sh
# macOS：出 zip 与 dmg
ditto -c -k --norsrc --noextattr --keepParent "空谷 Ondra.app" Ondra-macos.zip
hdiutil create -volname "空谷 Ondra" -srcfolder "空谷 Ondra.app" -ov -format UDZO Ondra-macos.dmg

# Android ARM64，先按 8.2.1 装配手机运行时
flutter build apk --release --target-platform android-arm64

# Web：静态产物，连不上本机内核
flutter build web --release     # → build/web
```

`ditto` 必须用 `--norsrc --noextattr`。`--sequesterRsrc` 会把扩展属性塞进 `__MACOSX/`，
解压端多出几百个 `._*` 叶文件，WinRAR 与部分解压工具还会误判为损坏。

**Windows 只能在 Windows 上构建**（MSVC 没有交叉编译），走 `.github/workflows/release.yml`：
Actions → Release build → Run workflow，结束后在 Artifacts 取 `ondra-windows`。

Windows 的构建前置比 macOS 多一步，而且**不能省**：`flutter build windows` 之前
必须先 `node tool\assemble_runtime.mjs`，否则 CMake 会因为找不到
`runtime\windows-x64\node.exe` 直接失败。

Windows 的运行时装配已接进 `release.yml`：发布 job 先跑
`node tool/assemble_runtime.mjs`，校验 `node.exe` 与 `sqlite3.exe` 后再执行
`flutter build windows --release`，最后同时产出 `.zip` 与 Inno Setup 安装包。
本地手工构建仍需先装配运行时，缺少 `runtime\windows-x64\` 会直接失败。

四条硬约束：关闭 App Sandbox（要拉起本机子进程）、不引入原生插件、GUI 应用自行探测 `dsh` 路径、数据目录独立（`DSH_HOME=~/.ondra/dsh`）。

### 8.4.1 dsh-ondra 与 Ondra-web

- **dsh 插件**：`dsh-plugin/` 是官方 DeepSeek Harness 0.2.2-rc.5 的 `dsh-ondra` 核心对话插件，注入空谷人格语气与最小本地记忆，只依赖官方 cordis。安装：`sh dsh-plugin/install.sh`；或从本版 Release 下载 `dsh-ondra-1.1.0.tgz` 后 `dsh plugin --profile <name> add dsh-ondra-1.1.0.tgz`。市场索引：<https://raw.githubusercontent.com/ntars/ondra/main/dsh-plugin/market/index.json>。
- **浏览器扩展**：`web-extension/` 提供 `Ondra-web` 侧边栏 + 新标签页双形态，用户自填 OpenAI 兼容 API，不依赖本地内核；`node web-extension/scripts/build.mjs --flutter --package` 产出 Chromium `.zip` / `.crx`、Firefox `.xpi` 与 Safari 工程 / zip，随本版 Release 以侧载包提供。商店 listing、截图、隐私政策在 `web-extension/store/`。
- 两个产物共用 `shared/persona/ondra-persona.json`，版本随空谷同号同 release，不创建插件或扩展专用 tag。商店上架、AMO 签名、Apple 签名公证与真机验收属于账号 / 人工环节。

### 8.5 升级与卸载

升级：替换 `.app`，数据目录不动。卸载：删除应用与 `~/.ondra/`（含会话、记忆、备份、日志），删除后不可恢复，操作前建议先用备份页导出一份。

### 8.6 容器化

桌面应用不做容器化；Web 构建产物为静态文件，可部署到任意静态托管，但无法连本机内核。

---

## 八、快速开始

```sh
flutter run -d macos            # 桌面：能起 dsh 子进程，中栏聊天可以真的说话
flutter run -d chrome           # 浏览器预览：无法起子进程，中栏聊天如实报错
tool/dev.sh                     # 开发预览：9060 起，带热重载（终端 r / R / q）
```

桌面上让中栏真的生成回复，需要两件事：

```sh
npm i -g @deepseek-ai/dsh       # 内核
export DEEPSEEK_API_KEY=sk-...  # 模型密钥
```

预期结果：启动屏显示「空谷 · 记得住，也帮得上」，进入三栏外壳；左栏十项可切换；中栏发送消息后返回正文与用量。

第一次打开会进入五步引导。第 4 步「连接 API」里，选「自定义 API」可点「测试连接」：它只向你填写的地址发一次最小 OpenAI 兼容补全请求（不跟随重定向，避免密钥被带到别处），并按 API Key、地址/模型、限流、超时给出原因。选「自动来源」时界面会明确写明它使用的是本机 Magpie 网关（`127.0.0.1:3425`，需要本机已安装并运行 Magpie），可点「检查本机网关」确认连通性；未运行 Magpie 时请改选自定义 API。

调试参数（仅 Web）：`?page=plugins` 直达某页、`?settings=1` 开设置、`?boot=hold` 停住启动屏。

### 桌面端的人设和关系

在 **设置 → 人设设定** 中导入 Markdown 文件、`.skill`、`.zip` 或 `.ondra` 人设包。有附件时，选择 **导入 Skill 文件夹**，选中直接包含 `SKILL.md` 的目录。单独导入 Markdown 只读取该文件。空谷按正文顺序装配人设，过长的正文受提示词预算限制。导入不会运行包内脚本。

如果 `meta.json` 的 `files` 和 `SKILL.md` 的「按需读取」「渐进披露」或 `References` 索引都列出同一份 `references/` 下的 Markdown，空谷会用剩余空间带上其中完整的 `## 聊天人格` 和 `## 聊天表达` 章节（也支持 `## Chat persona` 和 `## Chat voice`）。索引用反引号标出路径或使用 Markdown 链接。关闭 `includeExtras` 后跳过这一步。其他资料仍由模型按需读取。

导入成功后会自动选中角色。要换成另一个角色，点它旁边的 **使用**。在 **关系身份** 中可以保留「遵循 Skill 原设定」，也可以选择预设身份或填写自定义身份。点 **重连内核** 后生效。如果 Skill 已经写明关系，提示词会要求模型沿用原设定。身份只补充空白，单独改身份会保留对话和关系进展。

Skill 决定角色的个性和表达。空谷会根据当前对话、关系进展和主动联系的来由，提供接话、关心、相处分寸或分享日常的参考。比如，选择「长辈」后，如果人设没写怎么相处，空谷会建议在对方需要时分享经验，把决定留给对方。已有的 Skill 无需改写。模型在本次回复中判断哪些建议适用，空谷不会额外调用模型逐条检查人设。

在 **人设设定 → 关系与称呼** 中可以修改关系身份和界面昵称。右侧 **状态面板 → 相处进展** 会显示当前角色的阶段、记录天数以及熟悉、好感、信任、亲密四项读数。旧存档只显示已有的读数。

现实时间和剧情时间共用相处进展。每个角色只累计实际聊过的本地日期，同一天记一次，久别重逢也只算一次回访。旧存档保留已有天数和阶段。每段交流按你的表达量和有效交流时间计算，拆成多条发送不会多加分。间隔 20 分钟后另起一段。纯聊天角色也能走完五个阶段。

谈心会在已有的记忆提炼完成后自动补分，不需要单独开启模式。每段经核实的谈心，四维合计收益至少是同段普通交流的四倍，每项读数最高为 100%。提炼不可用时，普通进展照常累积。

桌面端按角色续聊，切回时恢复上次的聊天。首次升级时，当前角色接续旧版未标记角色的会话，旧文件保留，混合历史无法自动拆分。没有 `meta.json` 的包按内容生成角色 ID，改动后再导入会建立新角色。要在修改后接着聊，可先导出人设包，编辑时保留其中的 `meta.json` 和原 `slug`。

**长期记忆也按角色分开。** 单角色旧档中未标记的私人记忆归给该角色。多角色旧档按原话核实归属，无法确认的留在本机，暂停自动引用。明确公开的记忆仍可共享。

追问“那后来呢？”时，空谷可以在同一会话中接着回想刚提到的事件，最多两轮、十分钟，换话题即停止。提炼出的检索词只用于查找。比如撤回“投稿海风影展”后，单独说过的“拿到了银奖”仍可保留，获奖记录不会再从已撤回的投稿中借用展名。

桌面 API 使用 DeepSeek Flash 时，记忆提炼的默认输出上限为 4096 个 token，其他模型为 1200。手动设置优先，聊天上限不变。输出截断时保留原批，等下次提炼时缩小批次重试。

---

## 九、配置说明

| 键名 | 类型 | 默认值 | 必填 | 作用 |
|---|---|---|---|---|
| `DEEPSEEK_API_KEY` | 环境变量 | 无 | 聊天时需要 | 模型密钥 |
| `MAGPIE_API_KEY` | 环境变量 | 应用注入占位值 `local-loopback` | 否 | 本机网关凭据；空值会让手工路由直接失败 |
| `DSH_HOME` | 环境变量（子进程注入） | `~/.ondra/dsh` | 否 | 内核数据目录 |
| `ONDRA_DSH_HOME` | 环境变量 | 无 | 否 | 覆盖 `DSH_HOME` |
| `--dart-define` | 构建参数 | 无 | 否 | 构建期常量注入 |

数据与日志位置：`~/.ondra/user/ondra.db`（记忆）、`~/.ondra/dsh/`（会话与装配层）、`~/.ondra/backups/`（快照）、`~/.ondra/logs/transport.log`（传输）、`ondra-code.log`（插件）、`window.log`（窗口）。

热更新：插件装配层改动在下次连接内核时生效，正在运行的进程不会重读 YAML，界面会如实提示。

---

## 十、API 与模块说明

| 接口 | 形态 | 说明 |
|---|---|---|
| `plugin.json` | 清单 | 字段：`id` / `name` / `version` / `kind` / `layer` / `closable` / `owner` / `summary` / `provides` / `depends` |
| 插件 id 规则 | 命名 | `ondra-` 前缀 + 连字符；Dart 文件名仍用 snake_case |
| 注入 | `ctx.inject([...], cb)` | 回调式注入，服务全部就绪后执行；普通 `inject` 对未 provide 的服务不阻塞 |
| 投影 | `*_client.dart` | 界面与插件之间唯一一层，页面不直接 import 插件内部 |
| 模块注册 | `OndraModule` | 一个模块 = 侧栏一项 + 一个页面，装配表在 `ondra-ui/ui/registry.dart` |
| 内核协议 | JSON-RPC over stdio | 子进程 `dsh --profile ondra`，初始化握手与消息流 |

第三方内核（`cordis`、`dsh-base`）保留官方名，便于与上游一比一同步。

---

## 十一、目录结构

```text
Ondra/
├── lib/
│   ├── main.dart                 唯一入口：读人设 / 插件清单 → 接内核 → runApp
│   ├── app/                      根组件、窗口能力、版本与调试端口
│   ├── design/                   颜色 / 圆角 / 间距 / 字重、主题、页框、基元
│   └── plugins/                  一切能力都是 Cordis 插件
│       ├── cordis/               框架本体（4.1.0，原样引入）
│       ├── dsh-base/             内核
│       ├── ondra-core/           随包默认、不可关闭（UI 全在 ondra-ui/ 下）
│       ├── ondra-extensions/     随包默认、可关闭
│       └── ondra-custom/         用户自装
├── plugin-profile/               随包插件包快照（构建输入，见 8.4）
├── dsh-plugin/                   DeepSeek Harness 插件 dsh-ondra（人格 + 最小记忆）
├── web-extension/                Ondra-web 侧边栏 + 新标签页扩展
├── shared/persona/               人格与记忆契约单源
├── shared/window_geometry.h      三端原生窗口几何常量与纯计算
├── macos/                        原生窗口入口（无标题栏、960×600）
├── windows/                      原生窗口入口（内容区 960×600、最小同值、居中）
├── linux/                        原生窗口入口（内容区 960×600、最小同值、居中）
├── assets/                       品牌、人设、图标
├── benchmarks/                   基准 JSON（test/ondra_benchmark.dart 输出）
├── docs/                         design-notes.md、platforms.md、performance.md
├── tool/                         dev.sh、icons.sh、typecheck_plugins.sh、benchmark.mjs
└── test/                         1071 pass / 64 skip（`flutter test`）
```

---

## 十二、性能表现

### 12.1 本机基准基线（Dart 侧无头口径）

环境：macOS 27.3（Darwin 27.3.0，arm64）· Apple M5 Max · 128 GiB 内存 · Node.js v26.13.1 ·
Flutter 3.50.0 stable / Dart 3.14.0；日期 2026-12-31（UTC 14:37:48）；分支 `ntars/ondra-advance` @ `534bf6e`。
命令：`node tool/benchmark.mjs --iterations 5`（原始 JSON 见 [`benchmarks/baseline.json`](benchmarks/baseline.json)）。

| 指标 | 样本 | 最小 ms | 中位 ms | p95 ms | 最大 ms |
|---|---:|---:|---:|---:|---:|
| 首帧前读偏好（`settingsClient.load`） | 1 | 5.697 | 5.697 | 5.697 | 5.697 |
| BootScreen 首帧构建/布局 | 5 | 9.973 | 11.410 | 11.906 | 11.906 |
| 启动屏切主壳首帧构建/布局 | 5 | 27.000 | 29.986 | 33.039 | 33.039 |
| 切页首帧（10 个模块 × 3 轮） | 30 | 2.039 | 18.145 | 56.487 | 57.463 |

启动屏固定停留 700ms 是 fake clock 配置值，不计入上表；切页中位帧耗时换算的
`1000 / 18.145 ≈ 55.1` 只是同一 debug 无头口径的等效值，**不是**真机或 Release 显示 FPS。
口径：`flutter test` / `flutter_tester` 无头环境下真实 `OndraApp` 的 Dart widget 构建、
布局与帧调度；不含原生进程启动、engine 初始化、GPU 光栅化/vsync、首帧后内核与插件加载。
方法、逐模块中位数与边界见 [`docs/performance.md`](docs/performance.md)。

### 12.2 其他已实测指标

| 项 | 结果 | 条件 |
|---|---|---|
| 门禁与回归 | 158 通过 / 2 跳过 / 160 道门禁（135 JS + 23 Python + 1 shell + 1 Dart） | 脚本见 `tool/` |
| 备份去重 | 第二份快照新增 0 字节 | 32 个文件 / 437 KB，内容全同 |
| 记忆导入去重 | 原样导回两次均 0 新增、10 条跳过 | 10 条记忆 / 55 条原文 |
| 测试 | 1071 通过 / 64 跳过 | `flutter test` |

仍未实测：真机/Release 冷启动墙钟与 GPU 帧率、内存占用、长时间稳定性（见
[`docs/performance.md`](docs/performance.md) 的「还没测 / 待真机」）。

---

## 十三、安全与隐私

- **默认不联外网**：聊天默认走本机网关 `127.0.0.1:3425`。
- **密钥不进快照**：`.credentials.yaml` 明确排除在备份范围外；`logs/`、`cache/`、`tmp/`、`node_modules/` 同样不收。
- **沙箱关闭的代价**：为拉起本机子进程与读写用户目录，macOS 沙箱关闭，因此不上架 App Store、直接分发。
- **网页浏览有白名单**：`ondra-browser` 仅打开白名单内地址，且被动触发、左栏无入口。
- **第三方插件是受信任代码**：插件在应用进程内运行，不是安全沙箱；安装来源不明的插件前需自行评估。
- **漏洞上报**：见 [SECURITY.md](SECURITY.md)。

---

## 十四、兼容性说明

| 平台 | 状态 | 说明 |
|---|---|---|
| macOS | 正式版提供 `.dmg` / `.zip` | 关闭沙箱；无标题栏；960×600 |
| Windows | 正式版提供安装包 / `.zip` | 自带运行时；原生入口按内容区 960×600 居中，最小尺寸同值（保留系统标题栏） |
| Android | 正式版提供 `.apk` | ARM64 本机内核，单列聊天与全屏功能页 |
| Linux / iOS / 鸿蒙 | 工程已生成 | 未随 `1.1.0` 发布安装包；窄屏端非目标形态 |
| Web | 可构建 | 界面完整，受浏览器限制无法起子进程 |

运行环境：Flutter 3.50.0 stable / Dart 3.14.0；本版内核需要 Node.js 24.9+。字体缺失时自动降级到苹方 / 冬青黑 / 微软雅黑 / 思源黑。

---

## 十五、已知问题与限制

### 15.1 已知问题

| 问题 | 影响范围 | 临时规避 | 跟踪 |
|---|---|---|---|
| Web 端无法连内核 | 中栏聊天在浏览器里不可用 | 使用桌面端 | 设计边界 |
| Android 仅保持一条连接 | 切换角色时需要重连 | 需要多个角色并行回复时使用桌面端 | [角色切换说明](docs/desktop-personas.md) |

### 15.2 未实现功能

| 功能 | 原因 | 计划状态 |
|---|---|---|
| 群聊回看与成员权限模型 | 已启用读取侧、写入侧与通道桥接：读取侧：会话元数据（bot-core `threadKey` / `chatType`+`chatId` / `groupId` / 显式 `scope`）解析为窗口 scope（群聊 `group:<群id>`；私聊/桌面默认三档），经 `prompt-inject` 传给 `memory-recall` 的 `request.scope`；`loadCorpus` 把白名单放进 `listFacts` 查询条件、索引缓存键带 scope；群窗口按 scope 白名单可见本群 + `private`/`owner`/`public`，非群/未知窗口看不到群记忆，空/坏群 id 与冲突元数据退回默认三档，隐藏条目计入 `hidden` 与 `scope-hidden` 降级说明。写入侧：`memory-intake` 从会话元数据解析窗口 scope（群聊 `group:<群id>`、私聊/桌面 `private`）并在提炼请求中带 `scope`/`groupId`（队列持久化、按 scope 分批），`memory-extract` 在 `allowGroup=true` 时以 `scope='group'` + `scopeGroup=<群id>` 落库（`memory-core.addFact` 显式接受 `scopeGroup`，非群不写群号），`allowGroup=false` 仍按 `group-chatter` 拒绝提炼，群 id 缺失/非法/冲突按 `group-scope-invalid` 拒绝写入（不落 `private`、不落空群 `group`），判重与承诺路径同样按 scope 隔离。通道桥接（bot-core → dialogue）：通道回合按窗口向 `prompt-inject` 请求注入（`Injection.plan/render` 从 `request.context` 用其自己的 `windowScopeOf` 解析 scope，不复制第二套规则），注入正文并入 `tail` 进入 `buildMessages`（稳定前缀不变）；`inject.*` 仍写新格式 `session/persona`（session 为通道对话编号 `bot-<sha256(threadKey)[:60]>`，persona 取当前人设；召回时间线按原格式解析并按会话严格归属，通道会话与桌面会话不混用）。成功收尾（非失败/中止）后把整轮（user+assistant、turnId、messageId、threadKey 元数据）以 fire-and-forget 交给 `memory-intake.ingest`，同一 `threadKey+messageId` 不重复写入；群聊受 `allowGroup` 红线约束（默认 false 不提炼），群事实落 `scope='group'` + `scopeGroup=<群id>`、私聊落 `private`。群窗口通道一致性（第二十轮）：`memory-vector` 索引同步不再排除群，`vector_doc` 增加 `scope`/`scope_group` 列并按窗口 scope 过滤字面/混合/向量（含 IVF 路径）检索，旧索引缺 scope 行按既有口径降级为 public 并在日志/stats 说明（旧索引同步时本就不含群记录），缺群号旧群不进索引；`memory-recognition` 按 `corpusKeyOf(windowScope)` 分键缓存索引，`collect()` 把 `visibleScopes()` 放进 `listFacts` 查询条件并按 `recordVisible` 复核，索引块与同步/异步识别按窗口过滤，旧数据缺 scope 按 public 降级、缺群号旧群不可见；`memory-humanlike` 固定回忆建池、勾起与联想均按窗口 scope 白名单过滤（prompt-inject 把 windowScope 传给 ripple），群窗口可见本群 + 默认三档、非群/跨群不可见；`memory-recall` 把窗口 scope 透传给向量/再认探测。承诺/待办：`memory_promise` 与 `working_todo` 新增 `scope`/`scope_group` 列（旧库补列默认空串 → 按既有口径降级为 public，旧行本属默认三档），群聊默认仍不采集承诺/待办（`allowGroup=false` 红线不放松）；`allowGroup=true` 产生的群承诺/待办落 `scope='group'`+`scopeGroup=<群id>`（缺群 id 显式拒绝），`listOpen`/`listTodos`/`dueForReminder`/`dueDeadlines`/`overdue`/`promiseOf`/`todoOf`/`statusForFact`/`completeByText`/`remindThen` 按窗口 scope 隔离，桌面默认窗口与 `v_promise_deadlines` 唤醒视图排除群约定，prompt-inject 块①与 proactive-reason 收集按窗口 scope 取用。剩余项：`memory_fact` 无成员/发送者列，成员级权限未实现（安全默认群级 scope，sender 只用于线程隔离）；`private` 档内部仍无法按不同私聊会话区分；通道会话的召回时间线视角；群窗口语境因子仍按粗档 `scope` 比较（不影响隔离）；humanlike 固定回忆 `dice()` 接口已支持 scope，仓内暂无生产调用方（由宿主定时触发） | 已完成（读写两侧、群级权限、通道桥接、群窗口向量/再认/固定回忆与承诺/待办隔离；成员级待扩展） |
| 一条记忆多事件归属 | 已启用：事件成员表主键改为 `(fact_id, event_id)` 并加 `is_primary` 主事件标记；旧单主键 SQLite 库在内核 ensure 时事务迁移并重建只读视图，记忆链路分节展示主事件与其他事件；剩余项：召回分组仍按主事件确定性选取、事件 id 无标题、JSONL 后端未接图谱、真机旧档升级建议先备份 | 已完成（剩余项待扩展） |
| 多用户与云同步 | 与「数据留本机」定位冲突 | 不做 |

---

---

## 十六、更新日志

遵循 Keep a Changelog 与语义化版本。

---

## 十七、后续路线图

| 计划项 | 目标 | 状态 |
|---|---|---|
| Windows 发布包自带运行时与 exe 安装程序 | `1.0.0` | 已交付 |
| Windows / Linux 原生窗口尺寸下沉 | 下一正式版 | 已完成（待发版） |
| 记忆链路端到端可视化 | 下一正式版 | 链路视图、逐轮召回时间线、新日志角色/会话严格归属、逐条打分与逐通道路径/五/六因子落盘、事件阶段链及一条记忆多事件归属（复合主键/迁移/视图/界面分节）已完成（剩余：召回分组按主事件、事件标题、真机旧档升级确认） |
| 群聊回看与成员权限模型 | 下一正式版 | 群窗口读取链路（prompt-inject 会话 scope → memory-recall `loadCorpus` / 索引缓存键带 scope）、写入侧群 scope 落库（intake 解析会话元数据 → extract 按 `allowGroup` 写 `scope='group'` + `scopeGroup`，非法/缺失群 id 拒绝，判重/承诺继承）与 bot-core/dialogue 通道桥接（通道回合按窗口注入并进 `tail`，成功收尾后 fire-and-forget 交 intake，同轮去重，群聊受 `allowGroup` 红线）并完成群窗口向量/再认/固定回忆支持与承诺/待办提醒表 scope 隔离（`memory_promise`/`working_todo` 补 `scope`/`scope_group` 列，桌面默认与唤醒视图排除群约定）已完成（剩余：成员级权限、`private` 档内按私聊会话区分、通道会话的召回时间线视角、群窗口语境因子按粗档 scope 比较；humanlike 固定回忆 `dice()` 接口支持 scope 但仓内暂无生产调用方） |
| 帧率与冷启动基准测试 | 下一正式版 | 基线已完成（真机帧率待测） |
| 真实用户上手（首次引导） | 下一正式版 | 模型连接测试与网关说明已完成（首轮真实用户走查/安装包实测待补） |

均为非承诺计划，按实际需要调整。

---

## 十八、参与贡献

- 开发环境：Flutter stable / Dart 3.14+ / Node.js 24.9+。
- 自检三件套：`flutter analyze`、`flutter test`、`tool/typecheck_plugins.sh`。
- 分支模型：`main` 保持可构建；改动走 `feat/`、`fix/` 分支。
- 提交信息：`<type>(<scope>): <subject>`，scope 取 `ui` / `plugin` / `core` / `design` / `docs`。
- 新增插件须提供 `plugin.json`（字段见 `docs/api.md`）与 README，并在装配层登记依赖；四类目录、LAYOUT 与 manifest 的一致性由 `tool/check_layout.py` 检查。
- 详细流程见 [CONTRIBUTING.md](CONTRIBUTING.md)，行为准则见 [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)。
- 贡献者及其职责范围见 [CONTRIBUTORS.md](CONTRIBUTORS.md)。

---

## 十九、版权与许可

Copyright © 2024-2026 星玖工作室 Ntarstudio. Licensed under the MIT License.

本项目采用 **MIT 许可**，全文见 [LICENSE](LICENSE)。全部源码、插件、文档与构建脚本统一适用，不按目录区分，不存在第二套许可。

| 范围 | 处置 |
|---|---|
| 全部自研代码、插件、文档、构建脚本 | **MIT**，见 [LICENSE](LICENSE) |
| `assets/brand/` `assets/personas/` `assets/icons/` 与品牌界面 | 保留所有权利 |
| 第三方组件与字体归属 | 见 [THIRD-PARTY.md](THIRD-PARTY.md) |

再分发只需保留版权声明与许可全文，可商用、可闭源、可修改，**无传染性**。

`lib/plugins/cordis/` 是上游 Cordis 4.1.0 的发行包副本，许可为 MIT，版权归其作者。

「空谷」「Ondra」「星玖工作室」「Ntarstudio」等名称与标识归星玖工作室所有；代码许可只给代码权利，不给商标权。禁止引入 copyleft 组件（GPL / LGPL / AGPL / MPL）。

---

## 二十、第三方组件与商标声明

第三方组件摘要：

| 组件 | 用途 | 许可 |
|---|---|---|
| Cordis 4.1.0 | 插件框架（原样引入） | MIT |
| dsh 内核 | 对话与工具调用 | 随上游 |
| Flutter 运行时依赖 | 界面与渲染 | BSD-3-Clause |
| lucide 图标 | 界面图标 | ISC |
| MiSans | 中文字形（随仓库分发，官方原版） | MiSans 字体许可 |

完整清单、字体限制说明与商标条款见 [THIRD-PARTY.md](THIRD-PARTY.md)。

---

## 相关文件

- 平台支持矩阵：[`docs/platforms.md`](./docs/platforms.md)
- 功能清单：[`docs/features.md`](./docs/features.md)
- 设计札记：[`docs/design-notes.md`](./docs/design-notes.md)
- 架构说明：[`docs/architecture.md`](./docs/architecture.md) · 命名规范：[`docs/naming.md`](./docs/naming.md)
- 分层解耦报告：[`docs/layer-decoupling-report.md`](./docs/layer-decoupling-report.md)
- 发布流程：[`docs/release.md`](./docs/release.md) · API 与模块参考：[`docs/api.md`](./docs/api.md)
- 架构决策记录（D-001 起，共 10 条）：[`docs/decisions/D-001.md`](./docs/decisions/D-001.md)
- 参与贡献：[`CONTRIBUTING.md`](./CONTRIBUTING.md) · 贡献者名单：[`CONTRIBUTORS.md`](./CONTRIBUTORS.md)
- 行为准则：[`CODE_OF_CONDUCT.md`](./CODE_OF_CONDUCT.md) · 安全策略：[`SECURITY.md`](./SECURITY.md)
- 许可全文：[`LICENSE`](./LICENSE) · 第三方组件与商标：[`THIRD-PARTY.md`](./THIRD-PARTY.md)
- English version: [`README.en.md`](./README.en.md)
