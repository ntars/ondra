/// 桌面端通过五步完成称呼、人设、通道、模型与权限的初次配置。
/// 手机端使用独立欢迎页，可直接进入模型设置。
///
/// ## 为什么是五步
///
/// 第一次打开时缺的不是「哪三句说明」，而是一组必须定下来的选择：她怎么叫你、
/// 人设要多鲜活、消息从哪里进来、模型由谁提供、本机有哪些权限。五步按依赖
/// 排序，每一步只问一件事，并在「下一步」前落盘——中途退出不会记成已完成。
///
/// ## 为什么完成判据是 prefs
///
/// 「配置齐了没有」不能判断引导是否看过：用户可以先用默认配置，之后再改。
/// 引导的使命是第一次打开时把人带到可用状态，看过或主动跳过就不再出现。
///
/// ## 什么时候消失
///
/// 最后一步点「完成并开始使用」或「暂不授权，开始使用」，或点「跳过」，写 `onboardingDone`
/// 并原地移除——不用重启，也不用导航。`?welcome=0` 仍可给截图与对拍关掉引导层。
library;

import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../app/platform_capabilities.dart';
import '../../../../../app/prefs.dart';
import '../../../../../design/form_factor.dart';
import '../../../../../design/pressable.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../ui/shell_state.dart';
import 'onboarding_wizard.dart';

/// 首次启动标记在 prefs 里的键。
const String _doneKey = 'onboardingDone';

class OnboardingGate extends StatefulWidget {
  const OnboardingGate({super.key, required this.child});

  final Widget child;

  @override
  State<OnboardingGate> createState() => _OnboardingGateState();
}

class _OnboardingGateState extends State<OnboardingGate> {
  // `?welcome=0` 是给截图和对拍的开关：引导层盖住整屏，拍界面时必须能关。
  late bool _shown =
      readPref(_doneKey) != '1' && Uri.base.queryParameters['welcome'] != '0';

  void _finish() {
    writePref(_doneKey, '1');
    if (!mounted) return;
    setState(() => _shown = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown) return widget.child;
    if (ondraIsMobile && !ShellScope.of(context).settingsOpen) {
      return _MobileWelcome(
        onFinish: _finish,
        onConfigure: () {
          final shell = ShellScope.of(context);
          _finish();
          shell.settingsPane = ShellPane.modelApi;
          shell.settingsOpen = true;
        },
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (!ShellScope.of(context).settingsOpen)
          Positioned.fill(child: OnboardingWizard(onDone: _finish)),
      ],
    );
  }
}

class _MobileWelcome extends StatelessWidget {
  const _MobileWelcome({required this.onFinish, required this.onConfigure});
  final VoidCallback onFinish;
  final VoidCallback onConfigure;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final canConnect = ondraCapabilities.modelApi;
    Widget action(String label, VoidCallback onTap, {bool primary = false}) =>
        OndraPressable(
          onTap: onTap,
          radius: 18,
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: primary ? s.inverse : Colors.transparent,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: ondraText(
                OndraType.title,
                weight: OndraWeight.control,
                color: primary ? s.surface : s.ink80,
                height: 22 / 16,
              ),
            ),
          ),
        );
    return ColoredBox(
      color: s.surface,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: CustomScrollView(
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 26, 28, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '空谷  /  Ondra',
                          style: ondraText(
                            OndraType.control,
                            weight: OndraWeight.strong,
                            color: s.ink60,
                          ),
                        ),
                        const Spacer(flex: 2),
                        const SizedBox(height: 36),
                        Semantics(
                          header: true,
                          child: Text(
                            '欢迎使用空谷',
                            style: ondraText(
                              OndraType.pageTitle,
                              weight: OndraWeight.strong,
                              color: s.ink,
                              height: 28 / 20,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '在这里聊天，随时回看过去的对话和记忆。',
                          style: ondraText(
                            OndraType.control,
                            color: s.ink80,
                            height: 1.65,
                          ),
                        ),
                        const SizedBox(height: 32),
                        Text(
                          '你的资料保存在本机',
                          style: ondraText(
                            OndraType.title,
                            weight: OndraWeight.control,
                            color: s.ink,
                            height: 22 / 16,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '发送消息时，对话内容会交给你使用的模型服务处理。你可以在设置中更换服务。',
                          style: ondraText(
                            OndraType.body,
                            color: s.ink60,
                            height: 1.6,
                          ),
                        ),
                        const SizedBox(height: 44),
                        const Spacer(flex: 3),
                        if (canConnect)
                          action('配置模型 API', onConfigure, primary: true),
                        const SizedBox(height: 6),
                        action('开始使用', onFinish, primary: !canConnect),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
