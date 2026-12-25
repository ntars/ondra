# 空谷 Web 变更记录

本文件与仓根 `CHANGELOG.md` 同版本；只记已发布的扩展侧变更。

## 1.1.0（2026-12-25）

- 版本号与仓根 `pubspec.yaml` 同步至 `1.1.0`；扩展功能、manifest 与本地记忆逻辑保持原样。

## 1.0.6（2026-12-15）

- 首个可侧载浏览器扩展：Chromium MV3 侧边栏、Firefox sidebar_action、Safari 弹窗降级形态。
- 新标签页三栏外壳与「完整空谷 Web 构建产物」本地 iframe 入口。
- 用户自填 OpenAI 兼容 API，支持 SSE 流式回复、停止生成、中英 locale。
- 人格与记忆契约从 `shared/persona/ondra-persona.json` 单源同步；本机记忆可自动记录、召回与清空；API Key 只存 `storage.local`。
- 构建脚本产出 `.zip` / `.xpi` / `.crx` / Safari 工程；门禁校验 manifest 版本与资产名、无密钥、无远程代码注入。
