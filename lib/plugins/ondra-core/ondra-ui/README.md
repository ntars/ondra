# ondra-ui · UI 总层

核心插件（不可关闭）。只负责「把注册表里的条目画出来」，不认识任何具体页面。

## 组成

- `ui/chassis.dart`：三栏外壳、右栏宽度轨道（收纳 / 展开 / 进沉浸 / 退沉浸）与纸片布局。
- `ui/side_rail.dart`：左栏导航与账户入口。
- `ui/boot_screen.dart`：启动屏。
- `ui/registry.dart`：唯一装配表（`OndraModule`），顺序即左栏顺序，首项为聊天。
- `ui/shell_state.dart`：壳层状态（当前页、栏开合、主题、设置面板入口）。
- `ui/module.dart`、`ui/android_navigation.dart`、`ui/mobile_page_layer.dart`：模块契约与窄屏导航/覆盖层。

## 边界

- 页面与子插件在 `ondra-core/ondra-ui/` 下的兄弟目录中，通过注册表装配；`ondra-ui` 不 import 具体页面实现。
- 跨模块依赖只走 `contracts/`、`*_client.dart` 或已登记门面（见 `docs/architecture.md` 与
  `tool/check_layer_boundaries.py`）。
- 依赖：无；被各核心插件依赖。

## 测试

`test/smoke_test.dart`、`test/panel_swap_test.dart`、`test/settings_sheet_test.dart`、
`test/mobile_layout_test.dart` 与 `test/chat_bubble_layout_test.mjs` 覆盖壳层与布局回归。
