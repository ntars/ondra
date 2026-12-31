# ondra-onboarding

桌面端通过五步引导设置称呼、人设、通道、模型和权限。手机端的欢迎页可直接打开模型设置，或开始使用。两端都沿用已有的完成标记。

- 对外：首次使用的五步引导（`OnboardingWizard`）与 gate（`OnboardingGate`）
- 存储：每步点「下一步」时落盘并写 `onboarding.step`，重启后从该步继续；最后一步或「跳过」才写 `onboardingDone`
- 权限：macOS / Android 通过 `ondra/permissions` 原生通道查询屏幕录制与通知；Windows 屏幕捕获不需要单独授权，其他平台查不到时如实显示待确认
- 通道：外部通道凭据写钥匙串引用并启用插件；模型或通道保存失败时回滚本次已写入的配置与引用；Web 预览禁用外部通道并说明需桌面端
- 模型连接测试：自定义 API 在引导内可发一次最小 OpenAI 兼容补全请求（只访问所填地址、不跟随重定向；凭据/地址模型/限流/超时分别报原因）；「自动来源」明确提示依赖本机 Magpie 网关（127.0.0.1:3425）并可检查连通性
- 跳过：此前保存过人设细节但未走到第四步时，「跳过」会补一次内核刷新
- 测试注入：`OnboardingActions`（`onboarding_actions.dart` 为真实实现；`DefaultOnboardingActions` 可注入临时 `seedHome` / `dshHome`）
- 依赖：ondra-ui、ondra-settings、ondra-plugins、design
- 截图旁路：`?welcome=0` 仍然有效
