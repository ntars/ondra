import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Text;

import 'text_i18n.dart';

import 'i18n.dart';
import 'form_factor.dart';
import 'motion.dart';
import 'pressable.dart';
import 'primitives.dart' show OndraScroll;
import 'skin.dart';
import 'tokens.dart';

/// 一个轻量操作结果：成功 / 失败 + 一句人话。
///
/// 设置面板里那些动作（导出、清空、检查更新、提交反馈）产出的结论
/// 要能立刻显示给用户，而不是只写进日志。
class OndraNotice {
  const OndraNotice(this.text, {this.ok = true});

  const OndraNotice.fail(this.text) : ok = false;

  final String text;
  final bool ok;
}

/// 临时结果使用浮层，不占用正文高度。手机在顶栏下方显示，桌面沿用底部位置。
///
/// ## 为什么不阻塞
///
/// 这些结论都不需要用户「确认」——导出到哪个目录、缓存清了多少，
/// 都是一句话的事。用一个要点的对话框去挡，等于把提示做成了路障。
class OndraToast {
  const OndraToast._();

  static OverlayEntry? _current;

  static void show(BuildContext context, String text, {bool ok = true}) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final previous = _current;
    previous?.remove();
    previous?.dispose();
    final s = OndraSkin.of(context);
    OverlayEntry? entry;
    entry = OverlayEntry(
      builder: (_) => _ToastLayer(
        text: text,
        ok: ok,
        skin: s,
        onGone: () {
          if (_current != entry) return;
          _current = null;
          entry?.remove();
          entry?.dispose();
        },
      ),
    );
    _current = entry;
    overlay.insert(entry);
  }
}

class _ToastLayer extends StatefulWidget {
  const _ToastLayer({
    required this.text,
    required this.ok,
    required this.skin,
    required this.onGone,
  });

  final String text;
  final bool ok;
  final OndraSkin skin;
  final VoidCallback onGone;

  @override
  State<_ToastLayer> createState() => _ToastLayerState();
}

class _ToastLayerState extends State<_ToastLayer> {
  Timer? _gone;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    final hold = widget.text.length > 60 ? 5600 : (ondraIsMobile ? 2600 : 3200);
    _gone = Timer(Duration(milliseconds: hold), () {
      if (!mounted) return;
      if (!ondraIsMobile || OndraMotion.disabled(context)) {
        widget.onGone();
      } else {
        setState(() => _leaving = true);
      }
    });
  }

  @override
  void dispose() {
    _gone?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.skin;
    final mobile = ondraIsMobile;
    final safe = MediaQuery.paddingOf(context);
    return Positioned(
      left: mobile ? safe.left : 0,
      right: mobile ? safe.right : 0,
      top: mobile ? safe.top + 60 : null,
      bottom: mobile ? null : 40,
      child: IgnorePointer(
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: _leaving ? 0 : 1),
            duration: OndraMotion.durationOf(
              context,
              _leaving ? OndraMotion.hover : OndraMotion.panel,
            ),
            onEnd: _leaving ? widget.onGone : null,
            curve: OndraMotion.curveOf(context, OndraMotion.decel),
            builder: (context, t, child) => Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, (mobile ? -8 : 8) * (1 - t)),
                child: child,
              ),
            ),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              margin: mobile
                  ? const EdgeInsets.symmetric(horizontal: 16)
                  : null,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              decoration: BoxDecoration(
                color: s.dark
                    ? const Color(0xFF2A2E36)
                    : const Color(0xFF1C1F28),
                borderRadius: BorderRadius.circular(OndraRadius.pill),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      // 绿点只标真实在线状态：成功提示用中性浅色，
                      // 失败才是语义红。
                      color: widget.ok
                          ? const Color(0xB3FFFFFF)
                          : OndraColor.danger,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        widget.text,
                        maxLines: mobile ? 4 : null,
                        overflow: mobile ? TextOverflow.ellipsis : null,
                        style: ondraText(
                          OndraType.body,
                          color: const Color(0xFFF2F4F8),
                          height: 18 / 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 一个居中的小对话框：一句标题、一段说明、两三个按钮。
///
/// 只用于**需要用户做决定**的场合（清空数据是不可逆的，必须停一下）。
/// 结果提示走 [OndraToast]，不要拿这个当「知道了」用。
class OndraDialog extends StatelessWidget {
  const OndraDialog({
    super.key,
    required this.title,
    this.body,
    this.content,
    required this.actions,
    this.width = 380,
  });

  final String title;
  final String? body;

  /// 正文里的自定义内容（输入框、选项列表）。
  ///
  /// 不叫 `child`：它在视觉上是「说明下面的那一块」，在构造参数里排在
  /// `actions` 之前也读得通；叫 `child` 会撞上 `sort_child_properties_last`。
  final Widget? content;
  final List<Widget> actions;
  final double width;

  /// 弹出一个对话框，返回对话框关闭时带出的值。
  static Future<T?> show<T>(BuildContext context, Widget dialog) {
    if (ondraIsMobile) {
      // 交给 Navigator 管理返回键、焦点和读屏边界，沿用业务侧的关闭协议。
      return showGeneralDialog<T>(
        context: context,
        barrierDismissible: true,
        barrierLabel: t('关闭'),
        barrierColor: Colors.black.withValues(alpha: .38),
        transitionDuration: OndraMotion.durationOf(context, OndraMotion.snap),
        pageBuilder: (ctx, _, _) => _DialogScope(
          close: (value) {
            if (ModalRoute.of(ctx)?.isCurrent == true) {
              Navigator.of(ctx).pop<T>(value as T?);
            }
          },
          child: SafeArea(
            minimum: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: Center(
                child: Material(type: MaterialType.transparency, child: dialog),
              ),
            ),
          ),
        ),
      );
    }
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return Future<T?>.value();
    final completer = Completer<T?>();
    // 先声明再赋值：builder 闭包里要用到 entry 本身才能把它自己移除，
    // `late final` 在这里不算「已声明」，编译器会拒绝闭包里的前向引用。
    OverlayEntry? entry;
    entry = OverlayEntry(
      builder: (ctx) => _DialogLayer(
        onDone: (value) {
          entry?.remove();
          if (!completer.isCompleted) completer.complete(value as T?);
        },
        child: dialog,
      ),
    );
    overlay.insert(entry);
    return completer.future;
  }

  /// 关掉当前对话框并带出一个值。
  ///
  /// 对话框不是一条路由（它挂在 Overlay 上，`Navigator.maybePop` 拿它没办法），
  /// 所以按钮必须显式走这条路。找不到作用域时什么都不做——那说明这个按钮
  /// 不在对话框里，本来也不该关。
  static void close(BuildContext context, [Object? value]) {
    _DialogScope.maybeOf(context)?.close(value);
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    if (ondraIsMobile) {
      // 内容区可滚，动作栏固定在底部：长日志 / 长说明不能把「关闭」
      // 顶出屏幕；极矮的横屏下动作栏仍留在可视范围内。
      return Container(
        width: width,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: s.surface,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: ondraText(
                          OndraType.title,
                          weight: OndraWeight.strong,
                          color: s.ink,
                          height: 22 / 16,
                        ),
                      ),
                    ),
                    if (body != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        body!,
                        style: ondraText(
                          OndraType.body,
                          color: s.ink60,
                          height: 20 / 13,
                        ),
                      ),
                    ],
                    if (content != null) ...[
                      const SizedBox(height: 16),
                      content!,
                    ],
                  ],
                ),
              ),
            ),
            if (actions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: actions,
                ),
              ),
          ],
        ),
      );
    }
    return Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(OndraRadius.panel),
        boxShadow: OndraShadows.modal,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 正文可滚：手机上长文案（「清空全部数据」那段有六行）叠加系统
          // 字号放大后，超出屏高的部分会被直接裁掉。
          Flexible(
            child: OndraScroll(
              thumbVisibility: true,
              padding: const EdgeInsets.only(right: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: ondraText(
                      OndraType.title,
                      weight: OndraWeight.control,
                      color: s.ink,
                      height: 22 / 16,
                    ),
                  ),
                  if (body != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      body!,
                      style: ondraText(
                        OndraType.meta,
                        color: s.ink60,
                        height: 19 / 12,
                      ),
                    ),
                  ],
                  if (content != null) ...[
                    const SizedBox(height: 14),
                    content!,
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          // Wrap 而不是 Row：三个按钮（稍后 / 复制链接 / 打开发行页）
          // 在 360dp 屏上一行放不下，Row 会直接溢出。
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: actions,
          ),
        ],
      ),
    );
  }
}

/// 对话框的作用域：让任意深度的按钮都能把值带回去。
///
/// 为什么需要它：按钮在**调用点的闭包里**创建，捕获的 `context` 是设置面板那一层，
/// 不是对话框内部那一层。用那个 `context` 去找 Navigator，找到的是外壳的导航栈，
/// `maybePop` 会把整个页面弹掉或者什么都不做——两种都不是用户想要的。
class _DialogScope extends InheritedWidget {
  const _DialogScope({required this.close, required super.child});

  final void Function(Object? value) close;

  static _DialogScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DialogScope>();

  @override
  bool updateShouldNotify(_DialogScope oldWidget) => false;
}

class _DialogLayer extends StatelessWidget {
  const _DialogLayer({required this.onDone, required this.child});

  final void Function(Object? value) onDone;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _DialogScope(close: onDone, child: _buildStack(context));
  }

  Widget _buildStack(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onDone(null),
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.32)),
            ),
          ),
          SafeArea(
            child: Center(
              // ConstrainedBox 把桌面的 380/460 固定宽度在窄屏上钳到
              // 「屏宽 - 32」：Container 的 width 只是期望值，受父约束钳制，
              // 所以 dialog 组件本身不用感知屏幕尺寸。
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width - 32,
                  maxHeight: MediaQuery.sizeOf(context).height - 96,
                ),
                child: GestureDetector(
                  // 拦住面板上的点击，不让它穿透到遮罩把对话框关掉。
                  onTap: () {},
                  child: child,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 对话框里的小按钮：描边那颗是「取消」，实底那颗是「确认」。
///
/// ## 为什么是 `value` 而不是让调用方自己 `Navigator.pop`
///
/// 按钮在**调用点的闭包**里创建，那个闭包里的 `context` 是设置面板那一层的，
/// 不在对话框的树枝里。拿它去 `Navigator.maybePop`，弹掉的是外壳那一页
/// （或者干脆什么都不做），对话框反而留在屏幕上——用户看到的是「点了没反应」。
///
/// 所以按钮只声明「按下去要带出什么值」，由 [_DialogScope] 负责关面板并
/// 把值填回 `Future`。调用点因此可以写 `await OndraDialog.show<bool>(...)`
/// 然后直接拿结果，不需要知道 Overlay 的存在。
class OndraDialogButton extends StatelessWidget {
  const OndraDialogButton({
    super.key,
    required this.label,
    this.onTap,
    this.filled = false,
    this.danger = false,
    this.value,
    this.closeAfter = true,
    this.enabled = true,
  });

  final String label;

  /// 按钮按下时**额外**要做的事。只关面板的按钮（取消、知道了）不需要它。
  final VoidCallback? onTap;
  final bool filled;
  final bool danger;

  /// 按下后带出的值。为 null 也照样关面板（`closeAfter` 管这件事）。
  final Object? value;

  /// 按下后是否关闭对话框。少数按钮（如「重试」）要留在原地。
  final bool closeAfter;

  /// 是否可点。禁用时保留位置与文字，但不关闭对话框、不触发回调。
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return _OndraDialogButtonBody(
      label: label,
      filled: filled,
      danger: danger,
      enabled: enabled,
      onTap: () {
        if (!enabled) return;
        onTap?.call();
        if (closeAfter) OndraDialog.close(context, value);
      },
    );
  }
}

class _OndraDialogButtonBody extends StatefulWidget {
  const _OndraDialogButtonBody({
    required this.label,
    required this.onTap,
    required this.filled,
    required this.danger,
    required this.enabled,
  });

  final String label;
  final VoidCallback onTap;
  final bool filled;
  final bool danger;
  final bool enabled;

  @override
  State<_OndraDialogButtonBody> createState() => _OndraDialogButtonBodyState();
}

class _OndraDialogButtonBodyState extends State<_OndraDialogButtonBody> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final enabled = widget.enabled;
    final bg = !enabled
        ? s.fill
        : widget.filled
        ? (widget.danger
              ? OndraColor.danger
              : (ondraIsMobile ? s.inverse : OndraColor.accent))
        : (_hover ? s.fillHover : Colors.transparent);
    final fg = !enabled
        ? s.ink25
        : widget.filled
        ? (ondraIsMobile && !widget.danger ? s.surface : Colors.white)
        : (widget.danger ? OndraColor.danger : s.ink80);
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: enabled ? (_) => setState(() => _hover = true) : null,
      onExit: enabled ? (_) => setState(() => _hover = false) : null,
      child: OndraPressable(
        radius: OndraRadius.pill,
        keyboard: true,
        onTap: enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: OndraMotion.durationOf(context, OndraMotion.snap),
          curve: OndraMotion.curveOf(context, OndraMotion.expo),
          constraints: ondraIsMobile
              ? const BoxConstraints(minHeight: 48)
              : null,
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: ondraIsMobile ? 13 : 7,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(OndraRadius.pill),
            border: widget.filled ? null : Border.all(color: s.line),
          ),
          child: Text(
            widget.label,
            style: ondraText(
              ondraIsMobile ? 15 : 12.5,
              weight: 500,
              color: fg,
              height: 18 / 12.5,
            ),
          ),
        ),
      ),
    );
  }
}
