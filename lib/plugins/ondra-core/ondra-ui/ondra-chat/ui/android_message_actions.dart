import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../design/dialog.dart';
import '../../../../../design/i18n.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/tokens.dart';

/// 安卓气泡的长按操作：普通长按弹本地整条消息菜单；只有点「选文字」
/// 才挂系统选区、手柄和文字工具栏。
///
/// 只保留官方有真实链路的动作——整条复制走 `Clipboard`，选字走框架的
/// `SelectionArea`。收藏、删除、回复各自需要额外存储或消息内核，不能
/// 只靠这一层假装有实现，所以这里的条目一个都不放。
class AndroidMessageActions extends StatefulWidget {
  const AndroidMessageActions({
    super.key,
    required this.mine,
    required this.text,
    required this.corners,
    required this.child,
  });

  final bool mine;
  final String text;
  final BorderRadius corners;
  final Widget child;

  @override
  State<AndroidMessageActions> createState() => _AndroidMessageActionsState();
}

class _AndroidMessageActionsState extends State<AndroidMessageActions> {
  final _menu = MenuController();
  bool _selectText = false;

  void _open() {
    HapticFeedback.selectionClick();
    _menu.open();
  }

  Future<void> _copy() async {
    _menu.close();
    try {
      await Clipboard.setData(ClipboardData(text: widget.text));
      if (mounted) OndraToast.show(context, '已复制', ok: true);
    } on Exception {
      if (mounted) OndraToast.show(context, '复制失败', ok: false);
    }
  }

  ButtonStyle _itemStyle(OndraSkin s) => TextButton.styleFrom(
    minimumSize: const Size(48, 38),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(OndraRadius.md),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 7),
    tapTargetSize: MaterialTapTargetSize.padded,
    foregroundColor: s.ink,
    overlayColor: s.fillSelected,
  ).copyWith(
    side: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused) &&
              FocusManager.instance.highlightMode ==
                  FocusHighlightMode.traditional
          ? BorderSide(color: s.ink80, width: 2)
          : BorderSide.none,
    ),
  );

  ShapeDecoration _decoration(OndraSkin s) => ShapeDecoration(
    color: s.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(OndraRadius.xl),
      side: BorderSide(color: s.line),
    ),
    shadows: OndraShadows.paper,
  );

  Widget _toolbar(BuildContext context, RawMenuOverlayInfo info) {
    final rect = info.anchorRect;
    final media = MediaQuery.of(context);
    final s = OndraSkin.of(context);
    final inset = Offset(media.padding.left + 16, media.padding.top + 8);
    // 取当前列表的实际边界，跟随多行草稿、键盘和底栏高度变化。
    final viewport = RenderAbstractViewport.maybeOf(
      this.context.findRenderObject(),
    );
    final overlay = Overlay.of(this.context).context.findRenderObject();
    final list = viewport == null
        ? Offset.zero & info.overlaySize
        : MatrixUtils.transformRect(
            viewport.getTransformTo(overlay),
            viewport.paintBounds,
          );
    final bottom = math.max(
      info.overlaySize.height - list.bottom,
      media.viewInsets.bottom + media.padding.bottom + 8,
    );
    final atEnd =
        (Scrollable.maybeOf(this.context)?.position.extentAfter ?? 0) <= .5;
    Widget action(String title, VoidCallback onTap, {bool first = false}) =>
        TextButton(
          autofocus: first,
          onPressed: onTap,
          style: _itemStyle(s),
          child: Text(
            OndraI18nScope.translate(context, title),
            textAlign: TextAlign.center,
            style: ondraText(
              15,
              weight: OndraWeight.title,
              color: s.ink,
              height: 1.4,
            ),
          ),
        );
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _menu.close();
      },
      child: TapRegion(
        groupId: info.tapRegionGroupId,
        onTapOutside: (_) => _menu.close(),
        // 按钮组可换行，容纳大字与译文，不缩小命中区域。
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            inset.dx,
            inset.dy,
            media.padding.right + 16,
            bottom,
          ),
          child: CustomSingleChildLayout(
            delegate: _MessageMenuLayout(
              anchorAbove: rect.topCenter.translate(0, -4) - inset,
              anchorBelow: rect.bottomCenter.translate(0, 4) - inset,
              preferBelow: atEnd,
              listTop: list.top - inset.dy,
            ),
            child: Stack(
              children: [
                // 上下各留 5dp 透明命中区，和按钮的 padded 最小触控高度对应。
                Positioned.fill(
                  top: 5,
                  bottom: 5,
                  child: DecoratedBox(decoration: _decoration(s)),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: FocusScope(
                    autofocus: true,
                    onKeyEvent: (_, event) {
                      if (event is KeyDownEvent &&
                          event.logicalKey == LogicalKeyboardKey.escape) {
                        _menu.close();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: SingleChildScrollView(
                      primary: false,
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        children: [
                          action('复制', _copy, first: true),
                          action('选文字', () {
                            _menu.close();
                            setState(() => _selectText = true);
                          }),
                        ],
                      ),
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

  @override
  Widget build(BuildContext context) {
    if (_selectText) {
      return _MessageTextSelection(
        onDone: () => setState(() => _selectText = false),
        child: widget.child,
      );
    }
    return RawMenuAnchor(
      controller: _menu,
      overlayBuilder: _toolbar,
      consumeOutsideTaps: true,
      child: widget.child,
      builder: (context, menu, child) {
        final selected = menu.isOpen;
        final s = OndraSkin.of(context);
        final tint = widget.mine ? s.surface : s.ink;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          // `onLongPress` 会进语义树，读屏也能触发这条操作。
          onLongPress: _open,
          onTap: selected ? menu.close : null,
          child: Semantics(
            selected: selected,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: widget.corners,
                color: selected ? tint.withValues(alpha: .07) : null,
                border: selected
                    ? Border.all(color: tint.withValues(alpha: .26))
                    : null,
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class _MessageMenuLayout extends TextSelectionToolbarLayoutDelegate {
  _MessageMenuLayout({
    required super.anchorAbove,
    required super.anchorBelow,
    required this.preferBelow,
    required this.listTop,
  });

  final bool preferBelow;
  final double listTop;

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    // 到底时优先使用末条下方空白。整屏长文两端都在屏外时停在
    // 安全区上沿，让出正文和编辑器，不移动列表。
    final above = anchorAbove.dy - childSize.height;
    final below = anchorBelow.dy;
    final maxY = size.height - childSize.height;
    final useBelow = below <= maxY && (preferBelow || above < listTop);
    return Offset(
      TextSelectionToolbarLayoutDelegate.centerOn(
        anchorAbove.dx,
        childSize.width,
        size.width,
      ),
      (useBelow ? below : above).clamp(0.0, maxY),
    );
  }

  @override
  bool shouldRelayout(_MessageMenuLayout oldDelegate) =>
      preferBelow != oldDelegate.preferBelow ||
      listTop != oldDelegate.listTop ||
      super.shouldRelayout(oldDelegate);
}

/// 显式选字态：挂上框架选区，进入即全选，清空选区或返回即退出。
class _MessageTextSelection extends StatefulWidget {
  const _MessageTextSelection({required this.onDone, required this.child});

  final VoidCallback onDone;
  final Widget child;

  @override
  State<_MessageTextSelection> createState() => _MessageTextSelectionState();
}

class _MessageTextSelectionState extends State<_MessageTextSelection> {
  final _area = GlobalKey<SelectionAreaState>();
  final _focus = FocusNode();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    // 等正文挂载并拿到焦点后再选字，避免选区先于段落布局建立。
    _focus.addListener(_selectOnFocus);
    _focus.requestFocus();
  }

  void _selectOnFocus() {
    if (!_focus.hasFocus) return;
    _focus.removeListener(_selectOnFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focus.hasFocus) {
        _area.currentState?.selectableRegion.selectAll(
          SelectionChangedCause.toolbar,
        );
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) widget.onDone();
    },
    child: SelectionArea(
      key: _area,
      focusNode: _focus,
      onSelectionChanged: (selection) {
        _hasText = selection != null;
        if (!_hasText) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_hasText) widget.onDone();
          });
        }
      },
      child: widget.child,
    ),
  );
}
