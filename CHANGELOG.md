# 变更记录

本文件只记**已发布**的变更，不预写未完成项。

每个版本的小节会被 `tool/release_notes.mjs` 抽出来，**原文**作为 GitHub Release 的正文（不再用 `--generate-notes` 的提交对比链接）。所以这里写的就是用户会读到的那段话。

## 1.1.0（2026-12-25）

- **桌面多角色并行**：在甲回复期间可切到乙继续聊，甲的回复仍留在甲的会话并计未读；草稿、待发附件、日程和情绪各自按角色保留。最多同时保持 3 个内核连接、2 路模型请求，本地模型同时生成 1 路，退出时停止后台轮转。「聊天节奏」替代旧的排队与插话选择。
- **Android 按角色续聊**：聊天 / 状态 / 插件 / 设置四栏、滑动头像切角色、系统文件选择器导入人设与恢复前检查；Android 同时只保持一条内核连接，随包内核限 ARM64，并提供 `ondraPreview` 体验版包名与 ABI 过滤。
- **提醒与记忆召回**：跨轮核对约定与改期，用户履约可增加信任；事件跨批进展按依据和版本串联，开启补查后可换说法再找一次。
- **分层解耦与清理**：`design` ← `app` ← `plugins` 单向依赖，共享纯契约层 `ondra-ui/contracts/`，跨模块 `*_io.dart` 归零；全项目清除历史来源注释与无关描述，删除过时状态文档与失效截图。
- **门禁与回归**：新增 `check_layer_boundaries.py` 与 `check_no_provenance_refs.py`（均带负向探针），共 150 道门禁全绿；`flutter test` 1012 通过 / 47 跳过。

## 1.0.6（2026-12-15）

- **dsh-ondra 核心对话插件**：新增仓内 `dsh-plugin/`，可装进官方 DeepSeek Harness
  0.2.2-rc.5 原生聊天界面。`lib/index.js` 从共享人格源注入人格语气，用最小本地
  JSON 记忆保存 / 检索 / 注入事实，全部注册包在 `ctx.effect` 中可卸载；宿主
  `systemPrompt` 缺席时按 `inject` 等待而不抛致命错。发布包 `dsh-ondra-1.0.6.tgz`
  与市场索引随空谷同号 release 发布，不另立插件 tag。
- **Ondra-web 浏览器扩展**：新增 `web-extension/`，提供侧边栏轻量聊天与三栏完整
  新标签页，对话由用户自填 OpenAI 兼容 API（地址 / Key / 模型），不依赖本地内核。
  Key 只存浏览器 `storage.local`，记忆本地持久化可清空；中英 locale、图标、隐私
  政策、商店 listing、截图与构建脚本齐备，产出 Chromium `.zip` / `.crx`、Firefox
  `.xpi` 与 Safari 工程 / zip；版本跟空谷同号，不建扩展专用 tag。
- **跨产物一致性**：新增 `shared/persona/ondra-persona.json` 作为人格与记忆契约的
  单源，`dsh-ondra` 与 `Ondra-web` 各自同步副本并纳入门禁；新增
  `tool/check_dsh_plugin.mjs` 与 `tool/check_ondra_web.mjs`，覆盖版本、结构、
  无硬编码密钥、负向探针与专用 tag 检查。
- **动效统一与减少动态效果**：补全 70 / 120 / 150 / 300ms 时长与曲线令牌，新增
  `OndraEntrance` 与默认路由转场；在系统开启「减少动态效果」时缩短或零化动效，
  启动、侧栏折叠与记忆星图按同一规则响应。
- **回归**：`flutter test` 906 通过 / 20 跳过；门禁 148 道（126 JS + 21 Python +
  1 shell）全绿；dsh 插件与 Web 扩展结构 / 运行自测通过。商店上架、AMO 签名、
  Apple 签名公证与真机演示仍按环境项记录。

## 1.0.5（2026-12-15）

- 启动还原：`chatClient.restoreHistory` 从 `runtime.start` 里拆成独立启动步，排在内核连接之前；
  内核连不上时历史仍先从磁盘还原，`check_chat_history.mjs` 26 项全绿。
- 装配一致性：清掉运行时目录里快照与 patch 都不引用的 `ondra-emotion-stage` 残留，装配从
  99 包回到快照真值 98 包；`check_seed_manifest.mjs` 新增「运行时装配 ↔ 仓库快照」双向核对，
  本机残留或漏装都会判红（CI 未装配时如实跳过）。
- 插件盲区：给 23 个「有实体、无专属门禁」的插件逐包补最小探针，验包实体、可导入、导出名、
  `apply`、注册动作、服务键与配置校验器；另有一道反证门禁，故意塞入不注册的假插件证明探针能判红。
- 配置段生命周期：`organ-gate`、`organ-host`、`install-doctor`、`vision`、`asr` 五处裸
  `schema.register()` 全改为 `ctx.effect` 包裹，卸载时释放段键，避免热重载撞「已登记」；
  新门禁扫描 651 个 JS，保证不再出现裸注册。
- 口径统一：README 的版本、下载链接、测试与门禁数字对齐当前真源——`flutter test`
  901 通过 / 20 跳过，门禁 146 道（124 JS + 21 Python + 1 shell）全绿；1.0.4 小节保留当时的
  实测数字作为历史记录。
- 回归：146 道门禁、插件类型自检与 901 项 Flutter 测试全部通过；`flutter analyze` 0 error；
  QQ 真机连接仍需填入 `APP_ID` / `APP_SECRET` / `TOKEN` 后复测。

## 1.0.4（2026-12-13）

- 插件装配：只为 apply 期缺了就会静默坏掉的 `ondra-config-schema` 补硬依赖边，
  修复 cordis 严格 `ctx.get` 下配置被丢空、真实启动打印 `schema 缺席` 的问题；
  可选服务保持软取，避免把「缺席也能降级」变成永久 pending。新增必需依赖门禁，
  拒绝指向缺失/已禁用 provider 的 inject，并在真实 mount 中同时检查配置降级告警
  与永久 pending。
- 模型服务：`ondra-impulse` 的模型端口从旧名 `ondra-magpie` 改为实际服务键 `magpie`，
  主动开口不再因找不到模型服务而静默降级；别名与压缩阈值测试同步到单 Magpie 口径。
- Agent 核心：插件装配集成测试改用当前 `tools.resolve` / `tools.executable` 契约，
  organ-gate 的工具准入、未知工具放行与拒绝工具不可执行在真实 agent loop 上重新验证，
  该测试 14 项断言全过。
- 撤回隐私：记忆内核把撤回指纹投影装到 `llm.adapterStream` 出站边界，直连
  `dsh-llm-pi-ai` 的会话历史也会把已撤回原话替换为「［已忘记］」，不再只在
  Magpie 分支生效；新增撤回出站门禁，覆盖正文/系统投影、无关内容保留、重放态剥离与幂等。
- QQ 通道：`bot-core` 改为默认常驻（只注册服务，不联网、不调用模型），QQ/企微/飞书/
  钉钉/微信五个平台适配器保持默认按凭证开启；新增 OneBot 真实 loopback 门禁，
  覆盖私聊、群聊、Bearer 鉴权与 `retcode` 失败。
- 工具与测试：同步工具在目标目录不存在时不再误判为「有未提交改动」；关系阶段、
  JSONL 记忆重启、同步 profile 等测试补齐当前服务契约。
- 回归：`flutter test` 890 通过 / 20 跳过；99 个 JS 门禁、21 个 Python 门禁与插件类型
  自检全部通过；QQ 真机连接需填入 `APP_ID` / `APP_SECRET` / `TOKEN` 后复测。

## 1.0.3（2026-12-09）

- 界面字体：MiSans 官方原版可变字体随仓库分发，不再运行时加载、不再本地子集化；
  `pubspec.yaml` 的 `fonts:` 直接打进各端构建，`LICENSE` 与来源字节数/sha256 一并入库，
  生僻字回退到系统中文字体，界面显示不受影响。
- §18 全端共性问题四个服务插件落地：`ondra-ledger` 两阶段主动账本（只读端口隔离）、
  `ondra-impulse` 主动开口机会编排（镜像投影）、`ondra-folio` 人设包按需读取、
  `ondra-settings-catalog` 设置目录与搜索；并配三问题联动验收门禁。
- §21：新增内置 GitHub 加速 `ondra-gh-accel`，三档后端 × 两种接管，只服务 GitHub 根域；
  默认关闭，端点未实装时全档 fail-closed、能力置灰，GPL 组件与主仓许可隔离。
- §22：北辰 API 注册入口源码落地，入口 URL 双源一致 + FNV 指纹门禁；
  browser 服务加锁定白名单（Dart 界面层同步过滤、锁定项不可删），打开链路不可被普通设置改写。
- 随包运行时：修正 dsh 0.2.2-rc.5 下 `filter-chain` 被静默禁用的问题，并按跨版本覆盖豁免规则
  让真实 mount 不再出现「与 dsh 不兼容」告警；P8 ① 有 agent-only 真装配门禁可复跑。
- §16.12 W28–W30：上游 dsh 命令工具 MIT 源码直接进仓（`vendor/dsh/`，版本钉住发布工作流），
  W29 找不到 Bash 时明确报「未安装 Bash」，W30 启动超时带五阶段耗时轨迹；
  装配时按版本比对覆盖同名包，来源哈希与本地补丁都有门禁核验。
- 记忆工具：新增 `read_history` 模型侧入口；自定义模型 API 可在桌面设置配置；
  人设附件按 v4 消息内容块回传。Windows CI 的环境依赖与写盘时序问题已修，三端测试可复跑。
- 回归：`flutter test` 874 通过 / 5 跳过；全量门禁 115 项、0 失败；
  `gates.yml` 与 `windows-test.yml` 在该提交上均成功。真机演示与 Windows 正式包复测仍按交接项处理。

## 1.0.2（2026-12-08）

- 记忆与承诺链路按手册实测表逐项收口，每项都配了门禁与反证：
  - 冲突判定先于相似合并（极性 / 数字闸前移），不再把「不再去北门」并进「要去北门」。
  - 回忆索引按内容指纹判新鲜度；已撤回原话不再参与署名统计。
  - 同事务回执按存储端口能力分流：不支持事务的后端走补偿写入，并如实报 `compensated-write` / `partial-write`。
  - 同一句承诺重放返回已有那条并标 `duplicated`，不再出现「统计 2 条、清单 1 条」。
  - 作者归属新增 `by_source`（`declared` / `defaulted`），「未知作者数为零」不再被当作归属证明。
- 版本锚定：新增 `factAt(id, at)` 与 `readingReceiptOf(turnId)`，公告正文订正后，
  昨天的阅读回执仍是当时交付的那一版；定稿采用按稿件 id + 正文版本，对调备选顺序不改结果。
- 排练与试演：排练里明确说「这件事是真的」按真请求处理；试演动作进进程内试演稿，
  不写待办与承诺，「采用这句」只复制文字，真提醒需再显式登记。
- 危机响应先给出本地关怀文本，再标记危机并结束本轮。
- 主动性与信任：长期变化（联系频率 / 关系阶段 / 长期性格）需排除礼貌、情境、角色诱导的依据，
  缺依据只保留当次感受与反思。
- 备份恢复：切换前核对跨文件引用，标题与续稿指向不同版本时直接停住，不再生成从未存在过的状态。
- 装配预检：未安装官方 dsh 包时用仓库骨架跑静态预检，如实列出缺失的上游依赖，不落盘、不补装。
- 回归：`flutter test` 869 通过 / 5 跳过；`flutter analyze` 0 error / 0 warning；
  86 个 JS 门禁与 17 个 Python 门禁全部 exit 0。

## 1.0.1（2026-12-05）

- 打包链路修复：种子 profile 的「受管模型段」原先插在第二个 insert 列表中间，
  列 0 的 flow 条目让 YAML 在 227:5 处报 bad indentation，windows / macos 的
  「装配随包运行时」自检直接失败、1.0.1 打不出包；现移回文件末尾的顶层补丁位。
- 同一个 profile 文件里 `ondra-store-memory` 只剩注释掉的 name 行，
  插件页 `readProfilePlugins` 抛「缺少包名」；改成散文注释。
- 版本号跟上：`lib/app/version.dart` 的 `ondraVersion` / `ondraBuild` → 1.0.1 / 25。
- 发布 job：逐个资产上传 + 三次重试 + 远端资产数与本地文件数比对
  （一次 `gh release upload ./*` 曾静默只传上去 3 个、exit 0，而 CI 是绿的）；
  「已存在但是草稿」的发行版转正 —— v1.0.0 就是这么在 Releases 页上消失的。
- 插件核心：新增 memory-core / emotion-core / persona 模块，
  以及 `ondra-data-migrate`、`ondra-snapshot` 插件与 20 余个
  `check_*.py` / `check_*.mjs` 检查工具，配 gates 工作流。
- `tool/check_scope_isolation.mjs`：CI 上没有用户真库时退化为空库 + `ensure()` 建表，
  不再直接判失败（本地绿、CI 长期红的直接成因）。

## 1.0.0（正式版）

- 首个正式发行版，对应 tag `1.0.0`。
- 三端发布包收束到同一版本：macOS `.dmg` / `.zip`，Windows 安装包 / `.zip`，Android `.apk`。
- Windows 发布流程在 CI 内装配运行时，并产出 Inno Setup 安装包。
- 内核装配、记忆链路、插件体系与多端界面按《Ondra-引擎开发手册》当前口径收束。
- 回归：七道门禁 exit 0；`flutter test --reporter expanded` 814 通过 / 4 跳过。
