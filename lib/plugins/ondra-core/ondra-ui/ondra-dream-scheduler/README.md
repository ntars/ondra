# ondra-dream-scheduler · 梦境调度（内核侧）

给「做梦」装唯一的定时器：数会话空闲多久、到点叫醒三支做梦实例
（闸式 `ondra-memory-dream` / 轻量 `ondra-memory-dream-light` / 荒诞 `ondra-memory-dream-surreal`），
并把今天的原话当素材递过去。分支怎么想、闸怎么过仍归 `ondra-memory-dream`。

## 行为

- 每段空闲只叫一次；任何会话事件都会重置闸门。顺序固定：浅睡 → 深睡 → 闸式 → 荒诞。
- 决策写成纯函数 `decide(idleMs, fired, settings)`；副作用收在 `SchedulerService`，定时器可注入。
- 素材取当天最后 N 条原话（单条截到 200 字）；没有 `ondra-diary` 时闸式/荒诞只记一行日志并跳过。
- 依赖全是软取：三个做梦实例与日记晚到也能用，缺席不崩。

## 配置

配置段 `dream-scheduler`，字段唯一真源是 `src/settings.ts`：
`enable` / `tick-ms`（默认 30000）/ `shallow-ms`（120000）/ `deep-ms`（300000）/
`gate-after-ms`（300000）/ `surreal-after-ms`（300000）/ `material-limit`（12）。

## 依赖与测试

- 源码在 `src/`，编译产物在 `lib/`；内核侧软取 `ondra-config-schema`、`ondra-diary` 与三支做梦服务。
- 测试：`test/dream_scheduler_test.mjs`（门槛、顺序、每段空闲只叫一次、素材截断与降级）。
