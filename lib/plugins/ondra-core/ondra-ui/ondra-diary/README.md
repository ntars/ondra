# ondra-diary · 日记（内核侧）

把对话原文按本地日期落盘：`~/.ondra/user/raw-days/YYYY-MM-DD.jsonl`，一天一个文件、一行一条原文。
不摘要、不改写、不截断——记忆库存的是提炼后的事实，日记存的是「那天到底听到了什么」。

## 行为

- 监听 `session/event` 的 `user/message` / `assistant/message`，每条到达就追加，不按轮攒。
- 「一天」按本地时区算（`dayOf(at)`），不是 UTC；目录名默认 `raw-days`，受配置段 `diary` 的 `dir` 约束。
- 写盘失败只记日志，不把已经发出的回复变成错误；不读取历史，只记装上之后发生的事。

## 对外

`ctx.get('ondra-diary')`：`append` / `read` / `days` / `verify` / `stats`。
配置段 `diary` 的字段唯一真源是 `src/settings.ts`（`enable` / `dir`）。

## 依赖与测试

- 源码在 `src/`（`index.ts` / `service.ts` / `settings.ts` / `types.ts`），编译产物在 `lib/`。
- 内核侧软取 `ondra-config-schema` 与 `ondra-path-layout`；界面不直接读日记文件。
- 测试：`test/diary_test.mjs`（7 天原文零丢失、只追加、十万字不截断、换行引号不破行）。
