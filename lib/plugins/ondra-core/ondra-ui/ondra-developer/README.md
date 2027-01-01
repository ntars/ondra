# ondra-developer · 开发者模式

「关于空谷」里的开发者模式（`about.developerMode`，默认关闭）对应的诊断视图与内存日志。
开关只影响本机显示和临时诊断，不重启内核、不触发额外模型请求。

## 组成

- `ui/inspection.dart`：`DeveloperJournal`，挂在每个 `ChatClient` 上，只存在进程内存（最多 32 轮 / 240 条事件），
  不写 session、日志或 profile；关闭模式或切换角色/清空时清空。
- `ui/inspection_views.dart`：视图入口（part：`inspection_widgets.dart` / `inspection_sections.dart` /
  `turn_details.dart` / `advanced_log.dart`），提供本轮详情、记忆筛选、模型连接、插件配置与高级日志。
- `ui/advanced_log.dart`：对话日志里的「高级日志」筛选与就地展开。
- `ui/turn_details.dart`：单轮回复下的「本轮详情」。

## 边界

- 默认只采摘要；「仅下一轮记录文本」授权只对下一次开始的发送生效，切换角色或新建对话会取消未使用的授权。
- 不记录请求头、附件载荷、工具参数或模型内部推理；长文本截断，常见凭据格式遮掩。
- 被 `ondra-chat`、`ondra-logs`、`ondra-status`、`ondra-plugins` 与 `ondra-settings` 只读复用；
  页面不直接改诊断内容。
- 依赖：`ondra-ui`。

## 文档与测试

使用说明见 [`docs/developer-mode.md`](../../../../../docs/developer-mode.md)。
测试：`test/developer_mode_test.dart`、`test/developer_inspection_test.mjs`、`test/developer_runtime_test.dart`。
