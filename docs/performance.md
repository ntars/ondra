# 性能基线（Dart 侧启动路径与切页帧耗时）

> 这份文档记录 `node tool/benchmark.mjs` 的一次真实本机基线，以及它**测什么、
> 不测什么**。数字会随机器、系统负载与 Flutter 版本变化，复现时以本机新鲜输出为准，
> 不要把这页当作绝对性能承诺。

## 怎么复现

```sh
node tool/benchmark.mjs --iterations 5
node tool/benchmark.mjs --table --out benchmarks/baseline.json
```

- 脚本会创建隔离的临时 `HOME`/`ONDRA_HOME`/`DSH_HOME`，不会读写真实 `~/.ondra`；
  不需要网络、后端或桌面会话。
- 找不到 `flutter` 或无法启动测试进程时打印 `SKIP` 并以 0 退出，不猜测数字。
- 默认把机器可读 JSON 打到 stdout；`--out` 同时写文件；`--table` 输出固定格式表格。
- 基准文件是 `test/ondra_benchmark.dart`（文件名不以 `_test.dart` 结尾，普通
  `flutter test` 不会把它当作回归用例执行）。

## 这次基线

| 项 | 值 |
|---|---|
| 日期 | 2026-12-31（UTC `14:37:48`） |
| 机器 | macOS 27.3（Darwin 27.3.0，arm64）· Apple M5 Max · 128 GiB 内存 |
| 工具链 | Flutter 3.50.0 stable / Dart 3.14.0 · Node.js v26.13.1 |
| 提交 | 分支 `ntars/ondra-advance` @ `534bf6e` |
| 命令 | `node tool/benchmark.mjs --iterations 5` |
| 原始 JSON | [`../benchmarks/baseline.json`](../benchmarks/baseline.json) |

| 指标 | 样本数 | 最小 ms | 中位 ms | p95 ms | 最大 ms | 平均 ms |
|---|---:|---:|---:|---:|---:|---:|
| 首帧前读偏好（`settingsClient.load`） | 1 | 5.697 | 5.697 | 5.697 | 5.697 | 5.697 |
| BootScreen 首帧构建/布局 | 5 | 9.973 | 11.410 | 11.906 | 11.906 | 11.075 |
| 启动屏切主壳首帧构建/布局 | 5 | 27.000 | 29.986 | 33.039 | 33.039 | 30.168 |
| 切页首帧（10 个模块 × 3 轮） | 30 | 2.039 | 18.145 | 56.487 | 57.463 | 22.453 |

切页逐模块中位数（ms，3 轮）：

| 模块 | 中位 ms |
|---|---:|
| 聊天（status） | 11.646 |
| 记忆星图（memory） | 16.280 |
| 历史对话（history） | 14.834 |
| 插件扩展（plugins） | 23.956 |
| 备份还原（backup） | 25.985 |
| 导入导出（transfer） | 24.188 |
| 使用教程（guide） | 19.370 |
| 对话日志（log-dialog） | 16.239 |
| 插件日志（log-plugin） | 17.624 |
| 系统日志（log-system） | 17.704 |

启动屏固定停留配置为 700ms；在无头测试的 fake clock 里它不会被真实等待，因此不计入上表。
由切页中位帧耗时推得的 `1000 / 18.145 ≈ 55.1` 只是同一 debug 无头口径的换算值，
**不是**真机或 Release 包的显示帧率。

## 测的是哪一层

`test/ondra_benchmark.dart` 在 `flutter test` / `flutter_tester`（headless、fake async、
debug/JIT）里加载真实 `OndraApp`，不启动内核子进程；页面数据用空 loader 隔离：

- 包含：`settingsClient.load()` 同步读隔离偏好；`OndraApp` 构建、布局、首帧调度到
  BootScreen 与主壳；10 个注册模块切页首帧的构建/布局与调度耗时。
- 不包含：原生进程启动、Flutter engine 初始化、GPU 光栅化与合成器 vsync、真实墙钟
  700ms 启动屏停留；首帧后的后台启动步骤（人设/插件加载、内核连接、备份调度）。
- 因此上面的毫秒数用于**回归比较**（同机改前后、定位哪个页面构建更重），不能当作
  用户实际看到的冷启动耗时或屏幕 FPS。

## 还没测 / 待真机

- 真机 / Release 模式的冷启动墙钟时间：进程拉起 → 原生窗口显示 → Flutter 首帧 → 主壳；
- 真机 GPU 帧率、掉帧与 `FrameTiming`（需要桌面会话与性能分析工具，CI 无真机）；
- 内存占用（RSS / 堆）与长时间运行稳定性；
- 内核就绪与首轮模型回复时延（依赖真实 runtime / 模型，另属集成实测）。
