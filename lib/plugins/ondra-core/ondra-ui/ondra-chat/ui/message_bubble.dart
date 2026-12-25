import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';

/// 短消息按文字收宽。长按启用系统选字与复制，流式回复期间不抢滚动焦点。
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
    const large = Radius.circular(19);
    const small = Radius.circular(6);
    return LayoutBuilder(
      builder: (context, box) => Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: box.maxWidth * (mine ? .84 : .92),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
          decoration: BoxDecoration(
            color: mine ? s.inverse : s.fillFaint,
            borderRadius: BorderRadius.only(
              topLeft: large,
              topRight: large,
              bottomLeft: mine ? large : small,
              bottomRight: mine ? small : large,
            ),
          ),
          child: streaming
              ? Text(
                  waiting ? (placeholder ?? '…') : text,
                  textWidthBasis: TextWidthBasis.longestLine,
                  style: style,
                )
              : SelectableText(
                  text,
                  textWidthBasis: TextWidthBasis.longestLine,
                  style: style,
                ),
        ),
      ),
    );
  }
}
