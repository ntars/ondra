import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../design/form_factor.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import 'android_message_actions.dart';

/// 短消息按文字收宽。安卓长按弹本地整条消息菜单，流式回复期间不抢滚动焦点。
class OndraMessageBubble extends StatelessWidget {
  const OndraMessageBubble({
    super.key,
    required this.mine,
    required this.text,
    required this.fontSize,
    this.streaming = false,
    this.placeholder,
  });

  final bool mine;
  final String text;
  final double fontSize;
  final bool streaming;
  final String? placeholder;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final waiting = streaming && text.isEmpty;
    final style = ondraText(
      fontSize,
      color: mine ? s.surface : (waiting ? s.ink60 : s.answerInk),
      height: 1.48,
    );
    final android = ondraIsAndroid;
    const large = Radius.circular(19);
    const small = Radius.circular(6);
    final corners = BorderRadius.only(
      topLeft: large,
      topRight: large,
      bottomLeft: mine ? large : small,
      bottomRight: mine ? small : large,
    );
    // 安卓普通态用不可选正文，长按交给本地菜单；显式选字时才挂系统选区。
    final content = streaming || android
        ? Text(
            waiting ? (placeholder ?? '…') : text,
            textWidthBasis: TextWidthBasis.longestLine,
            style: style,
            selectionColor:
                android ? style.color?.withValues(alpha: .22) : null,
          )
        : SelectableText(
            text,
            textWidthBasis: TextWidthBasis.longestLine,
            style: style,
          );
    return LayoutBuilder(
      builder: (context, box) {
        final bubble = Container(
          constraints: BoxConstraints(
            maxWidth: box.maxWidth * (mine ? .84 : .92),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
          decoration: BoxDecoration(
            color: mine ? s.inverse : s.fillFaint,
            borderRadius: corners,
          ),
          child: content,
        );
        // 安卓：长按先弹本地整条消息菜单，「选文字」再切回框架系统选字。
        // 桌面与 iOS 保持原来的长按选字复制。
        return Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: android && !streaming && text.isNotEmpty
              ? AndroidMessageActions(
                  mine: mine,
                  text: text,
                  corners: corners,
                  child: bubble,
                )
              : bubble,
        );
      },
    );
  }
}
