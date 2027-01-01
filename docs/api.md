# API 与模块参考

> 本文件解决什么问题：汇总 Ondra（空谷）对外可见的插件接口约定、内核协议与模块入口位置；使用步骤与安装见 [`../README.md`](../README.md) 第 8 章。

## 1. 插件清单 `plugin.json`

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | string | 插件唯一标识，必须等于目录名（`ondra-` 前缀 + 连字符，历史目录 `aliases` 例外） |
| `name` | string | 界面展示名（与 `assets/plugins/manifest.json` 对齐） |
| `version` | string | 插件版本（与 manifest 条目对齐） |
| `kind` | string | `implementation`（有 `src/` 或 `ui/`）或 `declaration`（不许有 `src/`） |
| `layer` | string | 插件分层，与目录一致：`core` / `extensions` / `custom` |
| `closable` | boolean | 是否允许用户关闭；`ondra-core` 恒为 false，`ondra-extensions` 为 true |
| `owner` | string | 维护归属（随包或用户目录） |
| `summary` | string | 一句话职责；manifest 的 `desc` 以它开头 |
| `provides` | string[] | 提供的服务名 |
| `depends` | string[] | 依赖的服务名 |

每个插件目录还必须有非空 `README.md`；四类目录（`ondra-core/`、`ondra-extensions/`、
`ondra-custom/`、`dsh-base/`）与 `lib/plugins/LAYOUT.md`、`assets/plugins/manifest.json`
的一致性由 `tool/check_layout.py` 检查（含正反自测）。

## 2. 插件注入与投影

| 接口 | 形态 | 语义 |
|---|---|---|
| `ctx.inject([...], cb)` | 回调式注入 | 所依赖服务全部就绪后执行回调；普通 `inject` 对尚未 provide 的服务不阻塞 |
| `*_client.dart` | 投影层 | 界面访问插件能力的唯一通道；页面不直接 import 插件内部 |
| `OndraModule` | 模块注册 | 一个模块 = 侧栏一项 + 一个页面；装配表在 `ondra-ui/ui/registry.dart` |

## 3. 内核协议

| 项 | 值 |
|---|---|
| 传输 | JSON-RPC over stdio，子进程 `dsh --profile ondra` |
| 生命周期 | 初始化握手后进入消息流；断开即销毁子进程 |
| 适配层 | `rpc_frames.dart`（帧编解码）与 `chat_client.dart`（会话客户端） |
| 能力协商 | 端上是否可起本地子进程由 `ondraCapabilities.localSubprocess` 决定；不可用时走远端会话（R3）并关闭终端执行 |

## 4. 共享契约

| 路径 | 内容 |
|---|---|
| `shared/persona/` | 人格与记忆契约单源，Flutter 端与 `dsh-plugin/` 共同引用 |
| `dsh-plugin/` | `dsh-ondra` 插件：`lib/index.js` 注入人格语气，最小本地 JSON 记忆支持保存 / 检索 / 注入事实，注册包在 `ctx.effect` 中可卸载 |
| `web-extension/` | 浏览器扩展：侧边栏轻量聊天与三栏新标签页，用户自填 OpenAI 兼容 API |

## 5. 功能与降级登记

每项功能的来源、许可与端上降级方案登记在 [`features.md`](./features.md)；平台差异见 [`platforms.md`](./platforms.md)。

## 相关文件

- 架构说明：[`architecture.md`](./architecture.md)
- 命名规范：[`naming.md`](./naming.md)
- 发布流程：[`release.md`](./release.md)
- 功能登记：[`features.md`](./features.md)
- 项目入口：[`../README.md`](../README.md)
