# plugin-profile（构建输入快照）

这份目录**不是源码**，是内核插件树的编译产物快照，由
`tool/sync_plugin_profile.mjs` 从本机 dsh profile 生成。

## 它解决什么问题

内核按 `$DSH_HOME/profiles/<name>` 找装配层，而那条目录原本只能靠
「在本机跑一次应用、且 `~/Downloads/plugins` 里有插件源码」才存在。这意味
着干净机器（CI runner、同事的电脑）永远产不出可用的包。

有了这份快照，装配退化成纯文件操作：`tool/assemble_runtime.mjs` 直接把
它拷进 `runtime/<平台>-<架构>/profile/`，首次运行时铺到
`$DSH_HOME/profiles/ondra`。

## 里面有什么

| 文件 | 作用 |
|---|---|
| `cordis.yml` | 装配层根（内容是一个空列表，树由 patch 组合而来） |
| `cordis.patch.yml` | 真正的装配描述：哪 77 个插件、什么顺序、什么参数 |
| `package.json` | `dsh.profile.bundles` 是装配起点；`dependencies` 已清空（见文件内注释） |
| `compatibility.json` | 精确版本豁免：让按旧版 dsh 编译的插件（如 filter-chain 依 `@deepseek-ai/dsh-llm@0.2.2-rc.1`）能在随包 dsh 上装载。须列出**本机所有随包 dsh 版本**（本机 macos=0.2.2-rc.5、closure=0.2.1-rc.3），`check_runtime_boot.mjs` 会逐版本核对；release 用 `DSH_VERSION=0.2.2-rc.1`（精确匹配，无需豁免） |
| `node_modules/@ondra/*` | 77 个插件包，只保留 `package.json` 与 `lib/` |

裁剪掉的：`src/`（TypeScript 源码）、`.map`/`.md`/`.tsbuildinfo`。
运行时只需要编译产物。

## 怎么更新

插件版本变了之后：

```sh
node tool/sync_plugin_profile.mjs            # 从 ~/.ondra/dsh/profiles/ondra 同步
git diff --stat plugin-profile               # 先看变了多少
git diff plugin-profile/cordis.patch.yml     # 装配结构变了没有
```

**不要手动改这里的文件。** 它会被下次同步整体覆盖。要改插件行为，改
`~/Downloads/plugins` 里的源码、重新装进 profile，再同步。

例外（TTS Windows 后端）：本机没有那棵插件源码树时，为了在当前工作区修掉
`cordis-plugin-ondra-tts` 的 Windows 无系统后端问题，直接改了这里编译后的
`lib/*.js` 与 `package.json`（新增 `lib/branches/windows-sapi.js`，并把
`enable` 默认改为 `false`）。下次跑 `sync_plugin_profile.mjs` 之前，必须先把
这几处改动合回插件源码；否则同步会把修复覆盖掉。`runtime/<平台>/profile` 是
由本目录装配出的产物，出包前需重跑 `tool/assemble_runtime.mjs`。

例外（输出过滤链）：`plugin-profile/node_modules/@ondra/cordis-plugin-ondra-filter-chain`
的 `settings.js` 在 O-005 尚未就绪时现在会同时接受 kebab-case 与 camelCase，
避免 `min-chars` 被静默忽略后退回默认值。过滤判空时仍按原契约拒绝发送，不会
绕过安全过滤。合回插件源码前不要无条件重跑同步。

例外（本仓自带源码的两个包）：`@ondra/cordis-plugin-ondra-emotion` 与
`@ondra/cordis-plugin-ondra-relationship` 的源码就在仓库
`lib/plugins/ondra-core/ondra-ui/ondra-{emotion,relationship}/src`。这里的 `lib/`
是 `tsc` 的产物，改行为要先改 `src`、再编译、再同步回来。本机没有 `tsc`
（`npm ls typescript` 为空），暂时用 npx 缓存里的那份：

```sh
node ~/.npm/_npx/9ca470fa61f45e06/node_modules/typescript/bin/tsc \
  -p lib/plugins/ondra-core/ondra-ui/ondra-relationship/tsconfig.json
```

它一定会报 `TS2307: Cannot find module '@deepseek-ai/cordis'`（本仓插件不 import
cordis，源码里也没装它的类型），但 emit 照常完成，产物齐全。

警告（同步会删安全边界）：`~/.ondra/dsh/profiles/ondra/cordis.patch.yml` 是本机
运行态，12-01 之后没再跟仓库对齐。直接跑 `sync_plugin_profile.mjs` 会把本文件
里「安全边界」整段（`@deepseek-ai/dsh-fs-sandbox`、`sandbox-policy`、
`persistent-bash`、`bash-sandbox`、`shell-env`、`tool-bash`、`tool-fs`）、
`local-qwen` provider 与 T-P0-01 那段重启时序注释一起删掉，并覆盖本 README 上面
两条例外。同步之后必须 `git diff plugin-profile/cordis.patch.yml` 逐段核对，
把该留的段落手工补回来，别直接提交。

## 跨批事件记忆

一次比赛可能跨过很多次提炼。只沿相邻记忆查两步，用户问结局时可能只想起入围。
当前快照在原有提炼里标出属于同一件事的进展。图谱将角色、会话、事实版本、
原话时间、顺序和阶段记入 `memory_event_member`，正文和证据仍由记忆内核维护。
这些插件没有随仓的 TypeScript 源码。同步前要把本节改动合回插件源码，尤其注意
`memory-graph/lib/events.js` 和 `memory-recall/lib/event-query.js` 两个新增文件。

- 提炼频率与模型上限沿用现有设置。旧资料仍共用 1350 字符，最多四个记忆编号。
  提示和输出会多用少量 token。模型可以省略归属，程序不能凭相似词把两件事合为一件。
- 旧档按当下可用的 `continuation` 关系临时组织，保留原来的记忆、版本与八池归属。
  只问结局时优先带出结果，问经过时在原注入预算内取至多六个节点，按原话顺序展示。
  过期结论、撤回的依据和失效的检索别名不能用来证明当前结果。
- 索引随本地 SQLite 数据库保存。单独的记忆 JSON 导出目前不携带这张表，
  因而不能用它完整迁移事件分组。事件结局不参与承诺奖惩。

本地用 `node --test test/memory_events_test.mjs` 回放跨批、同批多事、撤回和旧档。
已装配 DSH 时可再运行 `node --test --test-name-pattern=event test/plugin_profile_integration_test.mjs`
核对重开数据库后实际发送给聊天模型的内容。两组均使用合成对话与本地模拟的模型响应。

## 聊天时的自主回忆

平时先照常注入记忆。用户追问往事、已有内容不够时，聊天模型可用
`read_history` 换词找一次，或展开一件事的经过。无需单独调用模型判断。
开启工具会增加少量输入。实际使用时，模型最多再生成一次回复。

在「设置 → 人设设定 → 记忆」开启「引用记忆」后，`memory-recall.assisted-recall`
有两档。重新连接内核后应用。原有 `history-window` 时间窗仍单独授权。

| 选项 | 配置 | 允许的操作 |
|---|---|---|
| 不补查 | `off` | 默认值。保留自动召回，不提供定向补查 |
| 仅记忆 | `search` | 按一至三个短词搜索，或按本轮已经想起的事件展开 |

旧设置 `verify` 按 `search` 读取。聊天工具不提供历史引文和相邻对话。
模型自己补出的词只匹配当前清晰度下可见的正文，防止通过猜中地名等细节反推已淡忘的信息。
用户原话触发的自动召回仍可使用经核实的引文和检索线索。手动查证和后台证据核验不受影响。

私有来源需与当前角色和会话一致。每个事件节点分别遵守原有的清晰度和撤回规则。
每轮最多一次，定向补查最多 800 字。另行开启的时间窗同样占用这一次机会。
两者共用每小时 3 次、每天 12 次的进程内额度。重启会重置计数。
单次搜索的候选不自动作为下轮追问对象，明确展开的事件仍沿用原有的追问有效期。

同一轮中用原生工具权限和现有模型通道续答。只把最终回复交给聊天过滤和会话记录，
不写入中间口播、参数或工具回执。主动开场、危机处理和缺少必要权限时不提供补查。
同步插件源码时需一并保留 `memory-recall/lib/recall-turn.js` 和
`filter-chain/lib/recall-stream.js`，并检查记忆内核的出站核验与 Magpie 续答协议。

用 `node --test test/memory_assisted_recall_test.mjs` 验证权限、清晰度和事件。
装配后用随包 Node 运行 `test/memory_recall_agent_test.mjs <dsh目录> <profile目录>`，
两处路径应来自同一套运行时。该测试只使用本地模拟响应，不需要 API 密钥。

## 插件页和角色表达

新增面向用户的插件时，在「插件扩展」里留一个能找到的入口。桌面版用
`desktop_extensions.dart` 归类，用 `plugin_config_catalog.dart` 声明可修改的偏好，
用 `plugin_display_names.dart` 提供名称。三者都用装配层的 `id`，包名只用于定位文件。
检查搜索、保存、重开和依赖保护。多个功能共用一项服务时，各自控制偏好，保留服务本身。

写角色时，建议把始终适用的世界观、性格、称呼、能力限制和表达习惯放在 `SKILL.md`
正文靠前的位置。例如「只用钟声回应，不能说话」。不要求额外的章节名或开关。
长篇经历、场景范例和背景资料可以放在附件，普通对话可按需查阅。
主动开场只使用当前已经装配的人设和上下文，不调用工具翻阅附件。
原有的聊天人格和聊天表达章节仍按原索引和预算加载。

同步快照时保留 `rhythm/lib/chat-layout.js`，分条时它会保护成对的动作和对白。
用户选定的回复过滤仍生效。用 `node --test test/chat_bubble_layout_test.mjs` 检查分条，
用 `flutter test test/profile_plugins_test.dart` 检查插件页。

## 为什么不能省

去掉它，四件事同时坏掉：新机器第一次打开就抛
`profile "ondra" does not exist`；CI 无法出带运行时的包；不同机器打出来的
包内容不一致（取决于本机装过什么版本的插件）；插件目录一旦被清理，出包能力
直接消失。
