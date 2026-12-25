/// 首次使用引导：五步完成称呼、人设、通道、模型与权限的初次配置。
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

import '../../ui/shell_state.dart';
import '../../../../../app/prefs.dart';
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
