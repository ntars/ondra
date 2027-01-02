import 'package:material_ui/material_ui.dart';

import '../../../../app/i18n.dart';
import '../../../../design/form_factor.dart';
import '../../../../design/glyph.dart';
import '../../../../design/skin.dart';
import '../../../../design/tokens.dart';

/// 手机一级页与详情页共用标题和返回键，操作区不会挤动下面的内容。
class MobilePageLayer extends StatelessWidget {
  const MobilePageLayer({
    super.key,
    this.headerAction,
    required this.title,
    required this.child,
    this.onBack,
    this.backLabel = '返回',
  });
  final Widget? headerAction;
  final String title;
  final Widget child;
  final VoidCallback? onBack;
  final String backLabel;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final android = ondraIsAndroid;
    final back = onBack == null
        ? null
        : GlyphButton(
            glyph: Glyphs.chevronLeft,
            tooltip: OndraI18nScope.translate(context, backLabel),
            hitSize: 48,
            glyphSize: 22,
            color: s.ink,
            onTap: onBack,
          );
    return ColoredBox(
      color: s.surface,
      child: LayoutBuilder(
        builder: (context, box) {
          // 横屏输入法只剩一两行时，把返回键放到编辑区左边。保持正文在同一个位置，
          // 改变方向不会重新创建输入框或丢失焦点。
          final short = android && box.maxHeight < 120;
          return Flex(
            direction: short ? Axis.horizontal : Axis.vertical,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (short)
                back == null ? const SizedBox.shrink() : Center(child: back)
              else
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    onBack == null ? 18 : 4,
                    4,
                    android ? 8 : 16,
                    4,
                  ),
                  child: Row(
                    children: [
                      back ?? const SizedBox(height: 48),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            OndraI18nScope.translate(context, title),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ondraText(
                              OndraType.pageTitle,
                              weight: OndraWeight.strong,
                              color: s.ink,
                              height: 28 / 20,
                            ),
                          ),
                        ),
                      ),
                      ?headerAction,
                    ],
                  ),
                ),
              Expanded(child: child),
            ],
          );
        },
      ),
    );
  }
}
