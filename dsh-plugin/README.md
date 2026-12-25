# dsh-ondra · 空谷核心 dsh 插件

面向 **DeepSeek Harness 0.2.2-rc.5** 的核心对话插件：把空谷（Ondra）人格语气注入
`systemPrompt`，并附带一个只落在本地的「最小记忆」。不依赖任何 `@ondra` 私有包，也不依赖
私有 cordis patch；运行期只用 Node 标准库 + 官方 `@deepseek-ai/cordis`（作为 peerDependency）。

## 安装

```sh
# 用 dsh CLI 把本目录作为插件加入 profile
dsh plugin --profile "${DSH_PROFILE:-desktop}" add ./dsh-plugin

# 或使用安装脚本（等价，找不到 dsh 时会给出随包 node + app.asar CLI 提示）
sh dsh-plugin/install.sh --profile desktop

# 市场索引源（官方 dsh「插件 → 发现 → 添加索引源」）
# https://raw.githubusercontent.com/ntars/ondra/main/dsh-plugin/market/index.json

# 门禁（结构 + 负向探针 + 运行时冒烟）
node tool/check_dsh_plugin.mjs
```

`package.json` 通过 `dsh.bundle.patch` 指向 `cordis.patch.yml`，插件加载后按
`id: dsh-ondra` / `name: dsh-ondra` 插入，不包含任何密钥。

## 配置

`cordis.patch.yml` 的默认配置：

| 字段 | 默认 | 说明 |
| --- | --- | --- |
| `personaPath` | 空 | 人格 JSON 路径。留空依次尝试仓根 `shared/persona/ondra-persona.json` 与包内 `shared/persona.json`（与共享人格源字节一致）。 |
| `memoryPath` | 空 | 记忆 JSON 路径。留空使用 `~/.dsh/ondra-memory.json`（不读取 `~/.ondra` 演示数据）。 |
| `maxFacts` | `8` | 通过 `systemPrompt.context` 注入的最多 active 记忆条数（1–64）。 |

环境变量：`ONDRA_PERSONA_PATH`、`ONDRA_MEMORY_PATH`、`ONDRA_LOCALE`（`zh` / `en`，默认 `zh`）。

## 行为

- **人格注入**：读取共享人格源 `shared/persona/ondra-persona.json` 的 `prompt` / `name` /
  `memoryContract`，注册 `ctx.systemPrompt.section({ name: 'dsh-ondra-persona', order: 50,
  text, interpolate: false })`。关闭插值是为了避免人格文本里的 `{{…}}` 占位符触发宿主
  `renderPrompt` 对未注册变量的报错。
- **最小记忆**：本地 JSON 数组，字段为 `id / category / text / salience / status /
  created_at`（遵循 `memoryContract`）；关键词（拉丁词 + 中文二元组）+ 显著度 + 最近活跃排序。
  写入使用临时文件 + rename 原子落盘。用户显式说「记住：…」时在同一次 `context` 调用中保存。
- **记忆注入**：注册 `ctx.systemPrompt.context({ name: 'dsh-ondra-memory', order: 60,
  text: fn, interpolate: false })`，每次返回最多 `maxFacts` 条 `active` 记忆的文本块。
- **卸载清理**：`systemPrompt` 的 section/context 注册与 `ctx.provide` 都包在 `ctx.effect`
  里，插件卸载时自动撤回。
- **fail-closed**：导出 `inject = ['systemPrompt']`，Cordis 会等宿主服务就绪再执行 `apply`，
  服务缺席时只保持 pending、不抛致命错；直接调用 `apply` 且服务缺少 `section`/`context` 时
  记录 `logger.warn` 并把状态标成 `disabled: true`。

## 可编程服务

插件通过 `ctx.provide('ondra-dsh-core', api)` 暴露（带 `ctx.effect` 清理），门禁与宿主可直接调用：

```js
const core = ctx.get?.('ondra-dsh-core');
core.recall('杭州', { limit: 8 });        // 返回最多 limit 条 active 记忆
core.remember('主人喜欢乌龙茶', { category: 'preference' });
core.forget('mem-xxxxxxxx');              // 按 id 或完整文本归档
core.persona;                             // { name, slogan, prompt, memoryContract, path }
core.status();                            // { disabled, reason, memoryPath, maxFacts, activeFacts, ... }
core.contextFor({ text: '我住在哪？' });  // 与 systemPrompt.context 相同的文本块
```

`/ondra` 命令行入口的提示文案随 `locale/zh.json`、`locale/en.json` 提供
（`command.help`），核心能力以 `ondra-dsh-core` 服务为准。

## 发布资产与版本

- 版本真源唯一：仓根 `pubspec.yaml` 的前三段（当前 `1.1.0`），`package.json.version` 与
  `CHANGELOG.md` 顶节保持一致。
- 插件名 / 包名恒为 `dsh-ondra`（无 npm scope）；发布资产文件名固定为
  `dsh-ondra-1.1.0.tgz`，不使用其它前缀。
- 门禁：`node tool/check_dsh_plugin.mjs`，通过时输出
  `OK dsh 插件门禁通过（N 项断言）`。

## 兼容性

目标宿主 DeepSeek Harness `0.2.2-rc.5`（`@deepseek-ai/cordis >=4.1.0`）。只覆盖核心对话
（人格 + 记忆 + zh/en locale），不含设置面板、侧栏或其它客户端 UI；`lib/client.js` 只是按
`dsh.client.platform = web` 契约登记的空模块。
