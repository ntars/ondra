# Ondra 功能登记（来源 / 许可 / 降级）

本文件按《空谷·会话内核开发手册》§15.6 第 5 步登记：**每新增一项功能，先查内核包 → 再查 pub.dev → 再查 dsh-Go 公开文档 → 写降级方案 → 在这里登记一行，并同步 README「十四、兼容性说明」与 `docs/platforms.md` 的兼容性矩阵。**

一行 = 功能 / 来源 / 许可 / 降级。来源如写「内核包」，表示 `runtime/<平台>-<架构>/dsh/node_modules/@deepseek-ai/` 下已有包，直接挂载、不从零写；写「本项目自研」表示内核与 pub.dev 均无现成实现。降级指该功能在 iOS / Web / OHOS 等不能起本地子进程的端上的行为，写不出降级的功能不进 v1。

## 功能登记

| 功能 | 来源 | 许可 | 降级（iOS / Web / OHOS） |
|---|---|---|---|
| 对话（会话主链、历史、压缩、工具调用、子代理） | 内核包 `dsh-agent` / `dsh-agent-loop` / `dsh-app-boot` / `dsh-session-*` + `dsh-sdk-minimal`；UI 四态机为本项目自研（`lib/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart`） | 内核包随上游 MIT；UI 为 MIT | iOS / OHOS / Web 走 §13.2 R3（`dsh web` + 原生客户端），内核在远端，本端只画 UI；无本地子进程仍可对话 |
| 插件（加载、排序、隔离、注入） | 内核包 `cordis` 4.1.0 / `cordis-plugin-loader` / `cordis-plugin-group` / `cordis-plugin-include`；装配快照 `plugin-profile/` | Cordis MIT；本项目插件 MIT | iOS（R3）与本端同构加载；Web / OHOS 只读——不加载用户自写插件，仅用随包闭包 |
| 终端工具（受控执行 + 沙箱档位） | 内核包 `dsh-bash-local` / `dsh-bash-sandbox` / `dsh-sandbox-policy` / `dsh-fs-sandbox` | 随上游 MIT | iOS / Web / OHOS 无本地子进程，功能关闭（见 `docs/platforms.md`）；这不是 bug，是能力边界，由 `ondraCapabilities.localSubprocess` 决定可见性而非 `Platform.is*` |
| 本地模型（运行时校验 + GGUF 导入 + 预热） | 内核包 `dsh-llm-pi-ai`；本地分支 `magpie-llamacpp` 与配置/预热为本项目自研（`lib/plugins/ondra-core/ondra-ui/contracts/plugin_config_catalog.dart`、`lib/app/model_warmup_controller.dart`、`lib/app/magpie_warmup.dart`） | 内核包随上游 MIT；本项目部分 MIT | iOS / Web / OHOS 无本地模型子进程，模型路由走远端 R3 网关；不预热（无本地 MLX 编译） |
| 附件（选取、base64 传递、类型拒绝） | 内核包 `dsh-attachment` / `dsh-attachment-local`；选取与界面在本项目（`ondra-chat` 输入条） | 内核包随上游 MIT；本项目 UI MIT | Web 仅上传；iOS / OHOS 走系统分享面板选文件，经 R3 远端会话传递 |
| 记忆分享（Markdown / JSON 文件导出与导入） | 本项目自研（`lib/plugins/ondra-core/ondra-ui/ondra-transfer/ui/shared_memory_file.dart`、`transfer_engine_io.dart`） | MIT | 浏览器预览如实提示到桌面端分享记忆 |
| 检查更新（查询发行版并打开官方发行页） | 本项目自研（`lib/app/update_check_io.dart`；只查询公开 Release，不自动下载或安装） | MIT | Web 刷新即更新；iOS / OHOS 无端上证据 |
| 备份 / 恢复 / 记忆提炼 | 内核包 `dsh-memory-*` / `dsh-session-*`；备份 UI 本项目自研 | 内核包随上游 MIT；UI MIT | 随会话在远端（R3）持久化；本端只做展示与导出 |
| 记忆链路（来源→事实→关联→回想） | 本项目自研 UI（只读 `v_memory_active` / `v_fact_all` / `v_link_all` / `v_memory_versions` / `v_memory_sources`） | MIT | Web 无本地库时如实说明读不到；iOS / OHOS 随远端会话只读展示 |
| 模型 API 连接测试 | 本项目自研（`lib/app/model_api_probe_io.dart`，只向用户填写的 OpenAI 兼容地址或默认本机 Magpie 网关发一次最小补全请求） | MIT | 浏览器预览不能直接测试连接，如实提示到桌面端测试 |
| 逐轮召回时间线 | 本项目自研 UI；数据来自内核 `ondra-prompt-inject` 写入的 `~/.ondra/logs/ondra-code.log` `inject.*` 记账（新格式预算行带 session/persona，旧格式降级；只读） | MIT | 浏览器预览读不到本机日志时如实说明 |
| 事件阶段链（只读，支持一条记忆多事件归属） | 本项目自研 UI；读 `memory_event_member` 的只读视图 `v_event_members` / `v_event_member_annotations`（事件成员由 `ondra-memory-graph` 写入，主键 `(fact_id, event_id)` + `is_primary`，旧单主键 SQLite 库在内核 ensure 时事务迁移；可选标注跟随主事件成员并受 `event-annotations` 开关控制） | MIT | 浏览器预览/旧库缺视图缺列或旧视图缺 `is_primary` 时按顺序推导并如实说明，不伪造阶段 |
| 身份 / 人设 / 情绪 / 危机干预 | 本项目插件闭包 `plugin-profile/node_modules/@ondra/cordis-plugin-ondra-*` | MIT | 与对话同构，R3 远端会话同样挂载插件闭包 |

## 不从零重写（§15.4 对齐）

JSON-RPC 框架（6 方法，直接写约 200 行）、SSH / 加密隧道（`dartssh2`）、Markdown 解析（现有实现）、代码高亮（`highlight`）、日期时区（`intl` + 内核时间戳）、图标（`flutter_svg` + 图标集）。内核与 pub.dev 已有现成实现时一律挂载，止步。

## 登记纪律

- 来源列写「内核包」的功能，改动内核时只动协议适配层（`rpc_frames.dart` / `chat_client.dart`），不动页面（§13.3 判据 3）。
- 许可列禁止引入 copyleft（GPL / LGPL / AGPL / MPL）；Cordis 为 MIT，dsh-Go 仅只读公开文档、代码不入库（§14.1）。
- 每登记一行，必须能指到 README「十四、兼容性说明」或 `docs/platforms.md` 的对应条目；本文件与代码 / 测试证据不一致时，以有端上证据的一方为准并修正另一方。
