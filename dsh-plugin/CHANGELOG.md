# dsh-ondra 更新记录

## 1.1.0（2026-12-15）

首个接入 DeepSeek Harness 0.2.2-rc.5 的核心对话插件版本（版本真源为仓根 `pubspec.yaml` 前三段）。

- 新增 `dsh-plugin/package.json`：包名 `dsh-ondra`（无 scope），`type: module`，
  `main: ./lib/index.js`，声明 `dsh.bundle.patch`（`./cordis.patch.yml`）、`dsh.client`
  （`platform: web`）、`files` 与 `engines`；peerDependencies 仅官方
  `@deepseek-ai/cordis >=4.1.0`，不含任何私有依赖。
- 新增 `dsh-plugin/lib/index.js`：`export const name = 'dsh-ondra'` +
  `apply(ctx, config)`。启动读取共享人格源 `shared/persona/ondra-persona.json`
  （`personaPath` 配置 / `ONDRA_PERSONA_PATH` 优先，回退包内字节一致的
  `shared/persona.json`）；用 `ctx.systemPrompt.section` 注册 `dsh-ondra-persona`
  （order 50，`interpolate: false`）；用 `ctx.systemPrompt.context` 注册
  `dsh-ondra-memory`（order 60）注入最多 `maxFacts` 条 active 记忆；所有注册包在
  `ctx.effect` 里随插件卸载撤回。
- 新增 `dsh-plugin/lib/memory.js`：仅用 Node 标准库的最小本地 JSON 记忆，默认
  `~/.dsh/ondra-memory.json`（`memoryPath` / `ONDRA_MEMORY_PATH` 可覆盖），字段遵循
  `memoryContract`（`id/category/text/salience/status/created_at`），关键词 + 显著度 +
  最近活跃排序，临时文件 + rename 原子写入；不读取 `~/.ondra` 演示数据。
- 新增 `dsh-plugin/lib/client.js`：按 `dsh.client` 契约登记空 web 模块，无界面面板。
- 新增 `dsh-plugin/cordis.patch.yml`：`- insert:` 单条 `id/name: dsh-ondra`，
  `config: { personaPath: '', memoryPath: '', maxFacts: 8 }`，不含任何密钥。
- 新增可编程服务 `ondra-dsh-core`（`ctx.provide` + effect 清理）：`recall` / `remember` /
  `forget` / `list` / `contextFor` / `persona` / `status`。宿主缺少 `systemPrompt` 服务时
  fail-closed：`logger.warn` 并返回 `disabled: true`，不抛致命错误。
- 新增 `locale/zh.json` 与 `locale/en.json`：meta、记忆注入标题、状态与 `/ondra` 帮助文案。
- 新增 `install.sh`：等价于 `dsh plugin --profile ${DSH_PROFILE:-desktop} add <本目录>`；
  找不到 dsh CLI 时输出随包 node + `app.asar` CLI 的手动命令并以非零退出，不静默失败。
- 新增仓库门禁 `tool/check_dsh_plugin.mjs`：校验版本三处一致、`dsh-ondra` 命名与发布资产名
  `dsh-ondra-1.1.0.tgz`、无私有依赖 / 私有 patch 引用 / 硬编码密钥、patch 结构唯一、
  locale 键齐全、人格副本与共享源字节一致，并用临时目录构造版本错配、错误 tag 前缀、
  私有依赖、重复 patch id 等负向样本验证门禁能红。
