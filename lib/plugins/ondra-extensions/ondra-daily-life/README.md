# ondra-daily-life · 每日生活

扩展插件（`ondra-extensions/`，可关闭）。按当前角色的生活表活动：周课表、当天安排与自动补充。
关闭每日生活只暂停按表活动，角色仍可找别的话题聊天。

## 界面

- `ui/daily_life_pane.dart`：生活表页；跟随 `foregroundHistory` 绑定当前角色，按角色读写 `week` / `save` / `draft`。
- `ui/weekly_schedule.dart`：周视图与状态词表（计划 / 进行中 / 已完成 / 待确认结果 / 已取消 / 已推迟 / 已中断）。
- `ui/weekly_schedule_dialogs.dart`：新增、编辑、模型生成与确认对话框。

## 内核侧

内核包 `@ondra/cordis-plugin-ondra-daily-life` 负责保存生活表、展开当天安排、自动补充与活动进度；
界面只通过 `ChatClient.dailyLife()` 请求，不直接读写生活表文件。自动补充按角色保存，默认每角色每天最多一次。

## 关闭与降级

- 关闭插件后生活表保留，但当前角色不再按表活动；已保存的安排照常可查看。
- 没有可用连接或角色未绑定时，页面如实报「无法读取本周安排，请确认已选择角色且每日生活正在运行」。
- 依赖：`ondra-ui`；不直接读全局单例。

## 测试

`test/daily_life_pane_test.dart` 覆盖周表读写、生成草稿、保存与开启、角色切换与关闭态；
内核行为见 `test/daily_life_test.mjs`、`test/daily_life_planning_test.mjs`。
