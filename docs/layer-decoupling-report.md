# 全项目深层分析与分层解耦报告（2026-12-25 · 第二轮契约化）

> 本轮目标：**只动结构、不动行为**。全部 UI、文案、协议、时序、数据格式与迁移前逐字一致；
> 所有验证以 `flutter analyze` 0 issue、`flutter test` 1012 通过 / 47 跳过、150 道门禁全绿为准。

## 1. 结论摘要

项目此前在文档里声明了 `design ← app ← plugins` 的分层，但没有门禁保护，实际已经形成双向依赖环：

- `lib/app/` 6 个文件共 10 条 import 指向 `lib/plugins/` 内部（含内核装配协议、聊天协议、设置业务键）；
- `lib/design/` 5 个文件共 6 条 import 指向 `lib/app/`，其中 `avatar_io.dart` 是完整的原生/平台 IO 实现；
- 内核插件侧（`plugin-profile/node_modules/@ondra/`）**反而很干净**：98 个包之间 0 条跨包 JS import，`inject` DAG 113 插件 / 151 条注入无环；
- 工具链 149 道门禁此前无任何分层 import 校验；本轮补足并接入 CI。

本轮把**表现层与宿主层彻底单向化**，把 6 组错位代码迁回各自所属层，新增带负向探针的
`tool/check_layer_boundaries.py`，并把「单向分层」写入 `docs/architecture.md`。
所有既有公开 API 保留兼容导出，`lib/main.dart` 启动顺序与装配时序未变。

## 2. 深层分析

### 2.1 代码规模与分层现状

| 维度 | 实测 |
|---|---|
| Dart 源文件 | `lib/` 241 个，`test/` 89 个 |
| 门禁 | 126 `.mjs` + 22 `.py` + 1 `.sh` = 149 道 |
| 内核插件快照 | `plugin-profile/node_modules/@ondra/` 98 包，`runtime/macos-arm64/profile/` 与快照 diff 为 0 |
| `inject` DAG | 113 插件 / 151 条 inject / 482 处服务键取值，全部有提供者且无环 |
| Dart 表访问 | 39 处读取全部走 `v_*` 视图，3 处写入命中导入器豁免 |
| 跨包 JS 依赖 | `@ondra` 包之间 0 条直接 import，全部经 `ctx.inject` 声明 |

### 2.2 解耦前的违规（按影响排序）

| 编号 | 原位置 | 问题 | 归属层 |
|---|---|---|---|
| V1 | `lib/app/debug_chat_probe_{io,stub}.dart` | app 直接依赖 `ChatClient` 并读 `messages`/`busy`/`queued` | 插件 UI（`ondra-chat`） |
| V2 | `lib/app/scheduled_notifications_io.dart` | app 直接读 `settingsClient` 业务键 `'general.notify'`，硬解析内核回执 | 插件传输层（`ondra-chat/ui/transport`） |
| V3 | `lib/design/avatar.dart` / `avatar_io.dart` / `avatar_stub.dart` | 设计层含 `MethodChannel('ondra/avatar')`、`Platform.isWindows`、PowerShell 脚本与文件读写 | 宿主层 `lib/app/` |
| V4 | `lib/design/brand.dart` 的 `OndraAvatar` | 设计组件依赖 `avatarStore` 状态 | 宿主层 `lib/app/` |
| V5 | `lib/app/i18n.dart` | 语言包被 `design/` 的 3 个文件直接依赖，形成 design→app 反向边 | 表现层 `lib/design/` |
| V6 | `lib/app/runtime_seed_io.dart` | 直接 import 插件 `profile_plugins_io.dart` 的 `appendBundledPluginEntries` | 纯文本装配模型上提 `lib/app/profile_yaml.dart` |
| V7 | `lib/plugins/.../profile_plugins.dart` 的 `profilePluginProtection` | 宿主侧的纯策略函数藏在插件 UI 层 | `lib/app/profile_yaml.dart` |
| V8 | `tool/check_misans_font.py` | 仍读旧文件名 `README_EN.md`（1181d99 已改名 `README.en.md`），门禁判红 | 工具链口径同步 |
| V9 | `O/ondra-chat/ui/relationship_reading.dart` | 非 `_io` 文件直接 `import 'dart:io'`、`Process.run`、`ondraSqliteCli`、`Platform.environment` | 拆成 `relationship_reading_model.dart` + `relationship_reading_{io,stub,store}.dart` |
| V10 | 6 处 `../../../../../../app/*` | 相对路径越过 `lib/` 包根（Dart 会截断，但在文件系统视角不可解析，造成门禁盲区） | 归一为 5 个 `..`，与包根深度一致 |
| V11 | `ondra-settings/ui/settings_spec.dart` 等 5 个纯文件 | 被 5 个 UI 模块跨目录直连，事实共享内核散落在各模块里 | 下沉 `ondra-ui/contracts/`，旧路径保留兼容重导出 |
| V12 | `ondra-memory/ui/memory_scope.dart` | SQL 常量与 `personaClient` 状态混在一个文件，状态/导入页只能直连 memory 模块 | 拆成 `contracts/memory_sql.dart` + `contracts/memory_current.dart` |
| V13 | `ondra-settings/ui/maintenance_io.dart` 的离线判定 | 导入页跨模块 `_io.dart` 依赖，只为复用 `maintenanceDataIsOffline` / `maintenanceOfflineHint` | 上提 `lib/app/offline_data_guard.dart`，跨模块 `*_io.dart` 清零 |

### 2.3 剩余耦合热点（本轮**不改**，避免触碰行为）

1. **导入页越权写记忆表**：`ondra-transfer/ui/transfer_engine_io.dart:1320/1373/1392/1416` 仍是
   `check_write_owners.py` 的 4 条已知豁免，绕过 `ondra-memory-core` 的不变量；修它需要接通插件调用通道，属行为变更。
2. **跨插件 UI 领域边 61 条**：绝大多数指向共享投影层（`*_client.dart` / `*_model.dart` / `ui/` 壳层），
   少数指向领域纯函数（`memory_scope.dart`、`relationship_reading.dart`）与 `chat_client.dart`；
   跨模块 `*_io.dart` 仅 1 条（`transfer_engine_io.dart → maintenance_io.dart`），已在门禁中登记。
3. **6 个登记门面与剩余条件导出差异**：`profile_config` / `notify` / `profile_plugins` /
   `maintenance` / `backup_actions` / `relationship_builder` 仍是跨模块服务门面；
   `stdio_transport` / `remote_transport` / `web_view` 的 `_io` 与 `_stub` implements 列表或基类
   仍有差异，`desktop_session_io` / `scheduled_notifications_io` 为 IO 专用内部实现。
4. **平台判定分散**：`lib/app/*_io.dart` 内 31 处 `Platform.is*` / `Platform.operatingSystem` 属平台适配本身；
   `design/form_factor.dart` 与 `design/native_glass.dart` 保留 2 处纯展示平台判断，已登记白名单。
5. **历史快照文档**：已删除过时的 `TODO.md`、`PROGRESS.md`、`docs/STATE.json`、
   `docs/FINAL_VERIFICATION.md` 与 `docs/HANDOFF.md`；当前真源为 `pubspec.yaml`、
   `CHANGELOG.md`、`README.md`、`docs/architecture.md` 与本轮门禁实时输出。

## 3. 本轮实施的解耦

### 3.1 文件迁移与职责归位

| 动作 | 源 → 目标 | 兼容措施 |
|---|---|---|
| 下沉 | `lib/app/i18n.dart` → `lib/design/i18n.dart` | `lib/app/i18n.dart` 保留一行 `export` |
| 上提 | `lib/design/avatar{,_io,_stub}.dart` → `lib/app/avatar{,_io,_stub}.dart` | 同步 3 个调用点与 `test/avatar_picker_test.dart` |
| 拆分 | `OndraAvatar` 从 `lib/design/brand.dart` → `lib/app/avatar.dart` | `brand.dart` 只留纯设计的 `OndraMark`；同步 4 个调用点 |
| 下沉 | `lib/app/debug_chat_probe{,_io,_stub}.dart` → `lib/plugins/ondra-core/ondra-ui/ondra-chat/ui/` | 3 文件整体迁移，条件导出不变 |
| 下沉 | `lib/app/scheduled_notifications_io.dart` → `lib/plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/` | 同步 `stdio_transport_io.dart` 与测试导入 |
| 上提 | `profile_plugins_io.dart` 的 YAML 纯解析 + `appendBundledPluginEntries` → `lib/app/profile_yaml.dart` | `profile_plugins_io.dart` 与 `profile_plugins.dart` 保留兼容导出 |
| 上提 | `profile_plugins.dart` 的纯策略 `profilePluginProtection` → `lib/app/profile_yaml.dart` | 原路径保留 `export ... show profilePluginProtection` |
| 拆分 | `O/ondra-chat/ui/relationship_reading.dart` → `relationship_reading_model.dart` + `relationship_reading_{io,stub,store}.dart` | `relationship_reading.dart` 保留 `RelationshipReading`、`relationshipLoader` 与全部 re-export；桌面读数逐字未改 |
| 归一 | 6 处越过 `lib/` 包根的相对 import（`6 个 ..` → `5 个 ..`） | Dart 语义等价，文件系统与门禁解析一致 |
| 契约化 | `settings_spec` / `plugin_config_catalog` / `persona_model` / `backup_model` / `relationship_reading_model` → `ondra-ui/contracts/` | 5 个旧路径保留 `export`，测试与工具导入不变 |
| 拆分 | `memory_scope.dart` → `contracts/memory_sql.dart` + `contracts/memory_current.dart` | 旧路径重导出两者，星图/状态/导入页共用同一 SQL |
| 上提 | `maintenanceDataIsOffline` / `maintenanceOfflineHint` → `lib/app/offline_data_guard.dart` | `maintenance_io.dart` 重导出；`transfer_engine_io.dart` 改依赖 app 层，跨模块 `*_io.dart` 归零 |
| 对齐 | `browser_store_stub.dart` 与 `backup_engine_stub.dart` 补上与 IO 端一致的可选参数 | Web 端忽略参数，桌面行为与签名完全不变 |
| 修正 | `tool/check_misans_font.py` 的 `README_EN.md` → `README.en.md` | 门禁恢复 22/22 PASS |

### 3.2 分层边界门禁

新增 `tool/check_layer_boundaries.py` 并接入 `.github/workflows/gates.yml`：

- `lib/design/`：禁止 import `lib/app/` 或 `lib/plugins/`，禁止 `dart:io` / `MethodChannel` / `Platform.is*`；
  `defaultTargetPlatform` / `kIsWeb` 仅允许 `form_factor.dart`、`native_glass.dart` 两处既有纯展示判断。
- `lib/app/`：除组合根 `ondra_app.dart` 与兼容重导出 `i18n.dart` 外，禁止 import `lib/plugins/`；
  `MethodChannel` 仅允许出现在 `*_io.dart`。
- `lib/plugins/ondra-core/ondra-ui/`：禁止新增跨模块 `*_io.dart` 依赖；非 `*_io.dart` 文件禁止
  `Platform.is*` / `MethodChannel`，3 处既有 Bridge 按文件登记例外。
- 同时校验**相对 import 目标在磁盘上存在**（按 Dart package 根截断语义解析），
  并禁止插件 UI 非 `_io.dart` 文件出现 `dart:io` / `Process.run` / `ondraSqliteCli` /
  `Platform.is*` / `Platform.environment`。
- 新增插件 UI **跨模块目标策略**：只允许 `contracts/`、`ui/` 壳层、`*_client.dart` 与
  6 个按路径登记的服务门面；跨模块 `*_io.dart` 与模块内部实现一律判红。
- 内置**负向探针**：合成 8 类违规源码，门禁必须逐条判红，防止空转。

`docs/architecture.md` 同步写明单向分层、组合根、兼容导出与全部白名单理由。

## 4. 行为保持证明

- **零逻辑改动**：所有迁移均为文件位置、相对 import 路径与纯函数原样搬移；未改任何
  UI 组件树、文案、设置键、协议字段、SQL、启动顺序或时序参数。
- **公开 API 兼容**：`app/i18n.dart`、`profile_plugins_io.dart`、`profile_plugins.dart` 保留重导出。
- **验证结果**：
  - `flutter analyze` → `No issues found!`
  - `flutter test` → **1012 通过 / 47 跳过 / 0 失败**
  - 150 道门禁（含分层门禁、契约层策略、来源措辞门禁与负向探针）→ **0 失败**
  - `git diff --check` → 通过

## 5. 后续建议（不触碰当前行为）

1. 为 `transfer_engine_io.dart` 建立「导入器服务端口」，由 `ondra-memory-core` 实现，逐步消除 4 条写表豁免。
2. 把 `lib/app/*_io.dart` 中平台能力判定陆续收敛到 `OndraPlatformCapabilities`，按能力而非平台名决策。
3. 持续用 `check_layer_boundaries.py` 与 `check_no_provenance_refs.py` 做棘轮：
   新增跨层依赖或来源表述必须先改文档再改白名单。
