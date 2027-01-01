# aliases · 键名对齐垫片

内核侧过渡件：合并版提供粗键（`store` / `emotion` / `modelBase`），运行态旧读者却按细键
（`ondra-store-sqlite` / `ondra-emotion-core` / `magpie`）取服务。本插件把新键的值懒绑定到旧键，
让旧读者一行不改仍能取到服务。

## 三条纪律

1. **懒绑定**：用 `ctx.inject([新键], cb)` 等新键真的出现再 `provide` 旧键，不在构造时 `ctx.get()`。
2. **不抢已有键**：旧键已有值时跳过并记一行 warn，不把「两个实现同时在」变成崩溃。
3. **能力闸门**：`ALIAS_TABLE` 里每组列出旧读者真正会调的方法；新服务缺一个就拒绝别名并 warn，
   旧读者自行走 `available === false` 降级，不拿到「长得像服务却调不通」的对象。

缺新键时静默退出；配置 `enable: false` 可整体关掉（排查「谁提供了这个键」时用），`verbose: true` 逐条打印别名。

## 目录与测试

- `src/index.ts` 是源码，`lib/index.js` 是编译产物（测试直接 import `lib/index.js`）。
- `plugin.json` 的 id 沿用目录名 `aliases`（历史包名 `@ondra/cordis-plugin-ondra-aliases`）。
- 测试：`test/alias_shim_test.mjs`（对照表、能力闸门、懒绑定、不抢键、拒绝不崩、可关闭）。
