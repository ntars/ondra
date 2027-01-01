# 平台支持

空谷 Ondra 1.1.0 的目标是**一套 Dart 代码，七个端**。平台原生入口只负责窗口外壳、
文件选择、通知等宿主能力；画面与交互在七个端上共用同一套 Flutter 代码，
差异只存在于「窗口外壳」和「输入方式」。

| 端 | 目录 | 状态 | 构建命令 | 工具链要求 |
|---|---|---|---|---|
| Android | `android/` | 正式版提供 APK | `flutter build apk --release` | Android SDK 35+、JDK 17 |
| iOS | `ios/` | 工程已生成，非目标形态 | `flutter build ios --release` | Xcode 16+、CocoaPods |
| Windows | `windows/` | 正式版提供安装包 / `.zip` | `flutter build windows --release` | VS 2022 + Desktop C++ |
| macOS | `macos/` | 正式版提供 `.dmg` / `.zip` | `flutter build macos --release` | Xcode 16+（仅有 CLT 不可用） |
| Linux | `linux/` | 工程已生成，未随 `1.1.0` 发布安装包 | `flutter build linux --release` | clang、ninja、GTK3 开发包 |
| Web | `web/` | 可构建，受浏览器限制 | `flutter build web --release` | 无 |
| HarmonyOS | `ohos/` | 工程已生成，非目标形态 | `flutter build hap --release` | 社区 OHOS Flutter SDK（见下） |

版本基线：**Flutter 3.50.0 stable / Dart 3.14.0**，全部依赖取最新正式版，
只使用 stable 通道。

桌面三端启动时按内容区 960×600 打开并居中，最小尺寸同值、不记忆上次尺寸：
macOS 在 `MainFlutterWindow.swift`，Windows / Linux 由原生入口与 `shared/window_geometry.h` 设置。

---

## 自适应规则

同一套三栏外壳在桌面 / Web 下有两种宽度形态，判定在
`lib/plugins/ondra-core/ondra-ui/ui/chassis.dart`；手机由平台判定（`ondraIsMobile`），不按宽度：

| 宽度 / 平台 | 形态 | 两栏行为 |
|---|---|---|
| ≥ 930 | 三栏并列 | 流内展开，宽度 200 / 280，切换带 200ms 过渡 |
| < 930（桌面窗口 / Web 预览） | 紧凑 | 两栏默认收起，展开时是覆盖式抽屉（不推挤内容） |
| Android / iOS（平台判定） | 手机 | 聊天是主界面，安卓底部导航 / iOS 抽屉；页面横向内距 20 → 16；Web 始终按桌面预览处理 |

---

## HarmonyOS（社区）

官方 Flutter 至今没有 HarmonyOS 目标，鸿蒙支持来自 OpenHarmony SIG 维护的
**Flutter 移植版**（`flutter_flutter`），它自带 `ohos` 平台模板与 `flutter build hap`。

```bash
# 1. 单独装一份移植版 SDK，不要与官方 SDK 共用同一个 PATH
git clone -b oh-3.22.0 https://gitee.com/openharmony-sig/flutter_flutter.git ~/development/flutter_ohos
export PATH=~/development/flutter_ohos/bin:$PATH

# 2. 校验：DevEco Studio / hvigor / OHOS SDK 就位
flutter doctor -v

# 3. 在本仓库生成 ohos/ 工程（只做一次，生成的工程要提交）
cd ondra
# 本仓库已预置 ohos/；仅在工程丢失时才重新生成
flutter create --platforms ohos .

# 4. 构建
flutter build hap --release
```

三个必须知道的前提：

1. **移植版与官方版是两份 SDK**，各自有独立的 `bin/flutter`、独立缓存。切端时切 PATH，
   不要试图让一份 SDK 同时出 `ohos` 和 `macos`。
2. **本仓库已预置 `ohos/`**。它是移植版模板生成的产物，手写会与 hvigor 的校验对不上；
   不要重建覆盖，后续与另外六个端一起演进。
3. **代码层面无需改动**：只要不引入带原生实现的插件，`flutter create` 生成壳之后
   直接就能跑。将来若必须引入插件，先确认该插件有 OHOS 实现（社区 `flutter_packages` 分支），
   否则该功能要在鸿蒙上做降级——这是唯一需要按端分支的地方。
