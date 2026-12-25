part of 'inspection_views.dart';

/// 展开时只向下滚动，留出上方的消息或标题。长正文不参与对齐计算。
void _revealOpening(BuildContext context) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    final item = context.findRenderObject();
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (item == null || !item.attached || position == null) return;
    final viewport = RenderAbstractViewport.maybeOf(item);
    if (viewport == null || !position.hasContentDimensions) return;
    final top = viewport.getOffsetToReveal(item, 0).offset;
    final height = position.viewportDimension;
    if (top - position.pixels <= height * .36) return;
    final target = (top - height * .18)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    final duration = OndraMotion.durationOf(context, OndraMotion.hover);
    if (duration == Duration.zero) {
      position.jumpTo(target);
    } else {
      unawaited(
        position.animateTo(target, duration: duration, curve: OndraMotion.expo),
      );
    }
  });
}

String _time(DateTime value) => [
  value.hour,
  value.minute,
  value.second,
].map((v) => v.toString().padLeft(2, '0')).join(':');

String _stamp(DateTime value) => '${value.month}/${value.day} ${_time(value)}';

String _duration(Duration? d) => d == null
    ? '未采集'
    : d.inMilliseconds < 1000
    ? '${d.inMilliseconds} ms'
    : '${(d.inMilliseconds / 1000).toStringAsFixed(2)} 秒';

class _Group extends StatelessWidget {
  const _Group({this.title, required this.children});
  final String? title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: OndraPanel(
      title: title,
      padding: EdgeInsets.fromLTRB(14, title == null ? 3 : 14, 14, 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const OndraHairline(),
            child,
          ],
        ],
      ),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
    child: Text(
      text,
      style: ondraText(13, color: OndraSkin.of(context).ink60, height: 1.5),
    ),
  );
}

/// Values stay on the right, with room for wrapping long identifiers.
class _Readout extends StatelessWidget {
  const _Readout(this.label, this.value);
  final String label;
  final Object? value;
  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: ondraText(13, color: s.ink60, height: 1.4),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Text(
              value == null || value == '' ? '未采集' : '$value',
              textAlign: TextAlign.end,
              style: ondraText(13, weight: 500, color: s.ink, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class TextCaptureOption extends StatelessWidget {
  const TextCaptureOption({super.key});

  @override
  Widget build(BuildContext context) =>
      _ForCurrentChat((client) => _Capture(client.inspection));
}

/// Consent is requested in conversation settings. Remind the sender at the
/// point of use without moving any of the existing composer controls.
class PendingTextCapture extends StatelessWidget {
  const PendingTextCapture({super.key});

  @override
  Widget build(BuildContext context) => _ForCurrentChat((client) {
    if (!client.inspection.armed) return const SizedBox.shrink();
    return Row(
      children: [
        Expanded(
          child: Text(
            '下一轮将记录提示词和回复',
            style: ondraText(12, color: OndraSkin.of(context).ink80),
          ),
        ),
        TextButton(
          onPressed: () => client.inspection.arm(false),
          child: const Text('取消记录'),
        ),
      ],
    );
  });
}

class _Capture extends StatelessWidget {
  const _Capture(this.journal);
  final DeveloperJournal journal;
  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return _Group(
      children: [
        Semantics(
          container: true,
          toggled: journal.armed,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => journal.arm(!journal.armed),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '仅下一轮记录文本',
                        style: ondraText(
                          14,
                          weight: 500,
                          color: s.ink,
                          height: 1.4,
                        ),
                      ),
                    ),
                    ExcludeSemantics(
                      child: OndraSwitch(
                        value: journal.armed,
                        onChanged: journal.arm,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            journal.armed
                ? '回到聊天发送下一条消息，在回复下方展开「本轮详情」查看。切换角色会取消记录。'
                : '默认只记摘要。开启后会保留下一轮的提示词、上下文和回复文本，可能含隐私。只保留最近一次文本，关闭开发者模式后清空。',
            style: ondraText(12, height: 1.5, color: s.ink60),
          ),
        ),
      ],
    );
  }
}

class _Fold extends StatefulWidget {
  const _Fold({
    super.key,
    required this.title,
    required this.hint,
    required this.body,
    this.embedded = false,
  });
  final String title;
  final String hint;
  final WidgetBuilder body;
  final bool embedded;

  @override
  State<_Fold> createState() => _FoldState();
}

class _FoldState extends State<_Fold> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final children = <Widget>[
      Semantics(
        container: true,
        button: true,
        expanded: _open,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () {
              setState(() => _open = !_open);
              if (_open) _revealOpening(context);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: ondraText(
                            14,
                            color: s.ink,
                            weight: 500,
                            height: 1.4,
                          ),
                        ),
                        if (widget.hint.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            widget.hint,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: ondraText(12, color: s.ink60, height: 1.4),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    _open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 19,
                    color: s.ink60,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      if (_open) widget.body(context),
    ];
    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    return _Group(children: children);
  }
}

Widget _textBlock(String title, String value, int position) => _Fold(
  key: ValueKey((position, title)),
  title: title,
  hint: '${value.length} 字 · 仅本机查看 · 长文可滚动',
  body: (context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: SelectableText(
      value,
      minLines: 1,
      maxLines: 12,
      style: ondraText(13, color: OndraSkin.of(context).ink, height: 1.6),
    ),
  ),
);
