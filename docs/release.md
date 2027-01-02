# 发布流程与版本策略

> 本文件解决什么问题：说明 Ondra（空谷）的版本号来源、发布前门禁、三端构建与回滚方式。已发布版本的变更记录见 [`../CHANGELOG.md`](../CHANGELOG.md)。

## 1. 版本策略

- 版本号唯一来源：`pubspec.yaml` 的 `version` 字段（当前 `1.1.0+31`），格式为 `MAJOR.MINOR.PATCH[预发布]+构建号`。
- 预发布标识写在 `+` 之前（如 `2.0.0-alpha.1+31`）。
- GitHub tag 与版本主号同号，纯数字、无 `v` 前缀；与版本同号的 Release 由 tag 触发自动挂载三端产物。
- `CHANGELOG.md` 只记已发布变更，每版小节可被 `tool/release_notes.mjs` 原文抽出作为 Release 正文。

## 2. 发布前检查

1. 门禁与回归全绿（`tool/` 下脚本：135 JS + 23 Python + 1 shell + 1 Dart；当前实测 158 通过 / 2 跳过 / 160 道门禁，0 失败；本机未装配 runtime 时两道运行时门禁按 SKIP 计）。
2. `flutter test` 通过（1067 pass / 64 skip 为基线；本机未装配 runtime 时 17 个运行时集成测试跳过）。
3. `CHANGELOG.md` 写入本版小节，`pubspec.yaml` 版本号递增并带构建号。
4. 平台相关功能核对 `docs/features.md` 与 `docs/platforms.md` 的降级列。
5. 仓库不含构建产物、依赖副本或密钥；`plugin-profile/node_modules/@ondra/` 为随仓插件闭包，属预期文件。

## 3. 发布步骤

1. 提交版本变更（Conventional Commits），推送到 `main`。
2. 打 tag 并推送：`git tag 1.1.0 && git push origin 1.1.0`。
3. `.github/workflows/release.yml` 触发三端构建（Android / macOS / Windows 产物，Linux 由桌面工作流覆盖），自动挂到该 tag 的 Release。
4. 发行版已存在时只补资产、不覆盖说明；`dsh-ondra-1.1.0.tgz` 与市场索引随同号 Release 发布，不另立插件 tag。
5. 核对 Release 页产物与 `CHANGELOG.md` 小节一致，更新官网 <https://ai.ntars.cn/> 下载入口。

签名说明：三端构建均为未正式签名（APK debug 签名、Windows 未签名、macOS ad-hoc 签名），正式分发须另配 keystore 与公证。

## 4. 回滚

- 阻断缺陷：在 `CHANGELOG.md` 记修复项并递增 `PATCH` 发布新版本，不改写已发布 tag。
- 必须撤下 Release：删除对应 Release 与 tag，在 CHANGELOG 与 Issue 说明撤回原因与替代版本。

## 相关文件

- 命名规范：[`naming.md`](./naming.md)
- 架构说明：[`architecture.md`](./architecture.md)
- 变更记录：[`../CHANGELOG.md`](../CHANGELOG.md)
- 平台支持：[`platforms.md`](./platforms.md) · 功能登记：[`features.md`](./features.md)
- 安全策略：[`../SECURITY.md`](../SECURITY.md)
