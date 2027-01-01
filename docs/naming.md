# 命名规范

> 本文件解决什么问题：约定 Ondra（空谷）的仓库名、版本号、插件与文件命名规则，保证 README、GitHub About 与本文件三处一致。

## 1. 项目名称

| 项 | 值 | 说明 |
|---|---|---|
| 英文名 | `Ondra` | 仓库 `ntars/ondra`，Dart/Flutter 包名 `ondra` |
| 中文名 | 空谷 | 中文文档与站点使用 |
| 官网 | <https://ai.ntars.cn/> | |
| 版本号 | `1.1.0+31` | 语义化版本 + 构建号；预发布标识写在 `+` 之前（如 `2.0.0-alpha.1+31`） |

## 2. 插件与代码命名

- 插件目录名：`ondra-<name>`（小写连字符），Dart 文件名仍用 snake_case。
- 插件 `plugin.json` 字段固定为 `id` / `name` / `version` / `kind` / `layer` / `closable` / `owner` / `summary` / `provides` / `depends`。
  `kind` 只能是 `implementation`（有 `src/` 或 `ui/`）或 `declaration`（只有声明、不许有 `src/`）；
  每个插件目录必须有 `README.md`。字段、目录名、分层与 LAYOUT/manifest 的一致性由
  `tool/check_layout.py` 机械核对。
- 界面与插件之间只经过 `*_client.dart` 投影层，页面不直接 import 插件内部。
- 第三方内核（`cordis`、`dsh-base`）保留上游原名，便于与官方一比一同步。
- 随包插件：`ondra-core`（不可关闭）、`ondra-extensions`（可关闭）、`ondra-custom`（用户自装）。

## 3. 文件与目录

- `lib/` 放 Flutter 主体（`app/`、`design/`、`plugins/`）；`shared/` 放人格与记忆契约单源；`dsh-plugin/`、`web-extension/`、`macos/`、`android/`、`ios/`、`linux/`、`windows/`、`ohos/` 分别为各端与扩展入口。
- 文档文件名小写连字符（`engine` 记录除外）：`docs/design-notes.md`、`docs/platforms.md`、`docs/features.md`、`docs/privacy-defaults.md`。
- 平台目录名沿用 Flutter 官方约定（小写）。

## 4. 版本 tag

- GitHub tag 与 `pubspec.yaml` 的版本号主号一致，纯数字、无 `v` 前缀（如 `1.1.0`）。
- 插件 `dsh-ondra` 不另立 tag，发布包与市场索引随空谷同号 Release 发布。

## 5. 元数据三处一致

仓库描述（中文在前、英文在后，与 README 首屏及 GitHub About 逐字一致）：`空谷 Ondra：让 AI 变成你想见的任何人——逝去的亲人、见不到的人或任意虚拟角色，长期陪伴且数据只留本机；面向留守儿童与空巢老人，孤独经济、陪伴经济与银发经济方案。 | Ondra: turn AI into anyone you long to see, with lasting companionship and all data kept on your own machine.`

Topics（20 个，仅英文）：`affective-computing` `ai-companion` `ai-persona` `companionship` `dart` `desktop-app` `elderly-care` `emotional-ai` `emotion-model` `flutter` `llm` `local-first` `local-llm` `long-term-memory` `offline-ai` `plugin-architecture` `privacy-first` `silver-economy` `text-to-speech` `typescript`

## 相关文件

- 发布流程：[`release.md`](./release.md)
- 架构说明：[`architecture.md`](./architecture.md)
- 项目入口：[`../README.md`](../README.md) · [`../README.en.md`](../README.en.md)
