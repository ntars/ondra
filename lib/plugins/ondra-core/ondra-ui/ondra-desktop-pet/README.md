# ondra-desktop-pet · 桌宠窗

把一只宠物放到桌面图标层之下（macOS 独立 `NSWindow`，不吃点击、不抢 key、不随 Exposé 移动），
手机上则作为整屏应用内的桌面宠物使用。

## 组成

- `ui/pet_window.dart`：`PetWindowBridge` 四个命令（显示 / 隐藏 / 换图 / 自检）；层号必须恰好比桌面图标低一层，
  没有原生实现时返回 `null` 不抛错（桌宠是装饰，缺席不影响功能）。
- `ui/face_binding.dart`：六层立绘（body / head / brow / eye / mouth / blush）与情绪六轴到层姿态的纯函数映射。
- `ui/pet_figure_view.dart`：用 `Stack` + `Transform` 叠六层；眼/嘴用裁剪表达闭合与张口。
- `ui/offline_pet.dart`：离线组装体（眨眼、口型、呼吸），时间从外部传入以便回放与测试。
- `ui/speech_bridge.dart`：系统 TTS 通道 `ondra/speech`；`ui/mobile_bridge.dart`：手机配对串解析与校验。

## 边界

- 原生侧：`macos/Runner/PetWindow.swift`、`macos/Runner/SpeechBridge.swift`（Dart 只发命令，不绘制窗口层级）。
- 依赖：`ondra-ui`；没有原生侧的平台上相关调用返回空/false，页面不崩。
- 不读取内核或网络即可站立、眨眼、说固定的话。

## 测试

`test/pet_window_test.dart`（层级与 Swift 源码一致性）、`test/face_binding_test.dart`、
`test/offline_pet_test.dart`、`test/pet_figure_view_test.dart`、`test/speech_bridge_test.dart`、
`test/mobile_bridge_test.dart`。
