import 'package:flutter_animate/flutter_animate.dart'
    show Animate, EffectEntry, FadeEffect, SlideEffect;
import 'package:material_ui/material_ui.dart' hide Text;

import 'motion.dart';

/// 列表/分组内容入场：淡入 + 轻微上移，同一组的相邻项按索引错峰出现。
///
/// 使用 flutter_animate 的 FadeEffect / SlideEffect，但由本组件自己的
/// AnimationController 驱动（而不是 Animate 组件的延迟 Timer），这样在
/// 减少动态效果、切换页面或组件销毁时能立即停住，不留下后台定时器。
///
/// 适合静态分组列表（教程条目、插件列表、设置分组）。流式内容不要用它：
/// 聊天消息仍用 [OndraEntrance] 的按消息 key 重播语义。
class OndraReveal extends StatefulWidget {
  const OndraReveal({
    super.key,
    required this.child,
    this.index = 0,
    this.stagger = const Duration(milliseconds: 45),
    this.maxStagger = 6,
    this.duration,
    this.offset = const Offset(0, 0.035),
  });

  final Widget child;

  /// 当前项在同组中的序号；超过 [maxStagger] 的项共用最后一档延迟。
  final int index;

  /// 相邻项错峰间隔。
  final Duration stagger;

  /// 错峰最多累计多少档，避免长列表末尾等待过久。
  final int maxStagger;

  /// 单项动画时长；默认 [OndraMotion.panel]。
  final Duration? duration;

  /// 起始位移（按子组件尺寸比例）；默认上移 3.5%。
  final Offset offset;

  @override
  State<OndraReveal> createState() => _OndraRevealState();
}

class _OndraRevealState extends State<OndraReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  bool _started = false;

  Duration _baseDuration() =>
      widget.duration ?? OndraMotion.panel;

  Duration _delay() =>
      widget.stagger * widget.index.clamp(0, widget.maxStagger);

  void _arm() {
    if (_started || OndraMotion.disabled(context)) return;
    final duration = OndraMotion.durationOf(context, _baseDuration());
    if (duration == Duration.zero) return;
    _started = true;
    _controller.duration = _delay() + duration;
    _controller.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (OndraMotion.disabled(context)) {
      _controller.stop();
      return;
    }
    _arm();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (OndraMotion.disabled(context)) return widget.child;
    final duration = OndraMotion.durationOf(context, _baseDuration());
    if (duration == Duration.zero) return widget.child;
    if (!_started) _arm();
    final delay = _delay();
    final curve = OndraMotion.curveOf(context, OndraMotion.decel);
    final owner = Animate(child: widget.child);
    const fade = FadeEffect(begin: 0, end: 1);
    final slide = SlideEffect(begin: widget.offset, end: Offset.zero);
    final fadeEntry = EffectEntry(
      effect: fade,
      delay: delay,
      duration: duration,
      curve: curve,
      owner: owner,
    );
    final slideEntry = EffectEntry(
      effect: slide,
      delay: delay,
      duration: duration,
      curve: curve,
      owner: owner,
    );
    Widget result = fade.build(context, widget.child, _controller, fadeEntry);
    result = slide.build(context, result, _controller, slideEntry);
    return result;
  }
}
