part of 'inspection_views.dart';

/// One more filter inside the existing dialogue log. The memory-only events
/// never go through the host's file logger.
class AdvancedEvents extends StatelessWidget {
  const AdvancedEvents({super.key});
  @override
  Widget build(BuildContext context) =>
      _ForCurrentChat((client) => _Events(journal: client.inspection));
}

class _Events extends StatefulWidget {
  const _Events({required this.journal});
  final DeveloperJournal journal;
  @override
  State<_Events> createState() => _EventsState();
}

class _EventsState extends State<_Events> {
  InspectionEvent? _open;
  String _query = '';

  bool _matches(InspectionEvent event) {
    if (_query.isEmpty) return true;
    if (_query.startsWith('#')) {
      return event.turn != null && '#${event.turn}' == _query;
    }
    return '${event.turn ?? ''} ${event.title} ${event.detail} ${_time(event.at)}'
        .toLowerCase()
        .contains(_query);
  }

  @override
  Widget build(BuildContext context) {
    final journal = widget.journal;
    final events = journal.events;
    final visible = events.where(_matches);
    final linked = {for (final turn in journal.turns) turn.number: turn};
    Widget row(InspectionEvent event) {
      final turn = linked[event.turn];
      final expanded = identical(_open, event);
      return Column(
        key: ObjectKey(event),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _EventRow(
            event,
            turn,
            turn == null
                ? null
                : () => setState(() => _open = expanded ? null : event),
            expanded,
          ),
          if (expanded && turn != null) _TurnBody(turn),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Hint(
          '仅本次运行，按事件实时更新。保留最近 ${DeveloperJournal.capacity} 轮、'
          '最多 ${DeveloperJournal.eventCapacity} 条事件。点带编号的记录可展开本轮详情。',
        ),
        if (events.isEmpty)
          const _Hint('还没有事件。发送消息或连接内核后可在这里查看。')
        else ...[
          OndraField(
            hint: '搜索 #轮次、模型、事件或错误码',
            height: 46,
            prefixIcon: Glyph(
              Glyphs.search,
              size: 16,
              color: OndraSkin.of(context).ink40,
            ),
            onChanged: (text) => setState(() {
              _query = text.trim().toLowerCase();
              _open = null;
            }),
          ),
          if (visible.isEmpty) const _Hint('没有匹配项。'),
          for (final event in visible) ...[
            const SizedBox(height: 6),
            row(event),
          ],
        ],
      ],
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow(this.event, this.turn, this.onTap, this.expanded);
  final InspectionEvent event;
  final InspectedTurn? turn;
  final VoidCallback? onTap;
  final bool expanded;
  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                onTap!();
                if (!expanded) _revealOpening(context);
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              SizedBox(
                width: 78,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_time(event.at), style: ondraText(12, color: s.ink60)),
                    if (turn != null)
                      Text(
                        '#${turn!.number}',
                        style: ondraText(12, color: s.ink45),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      event.title,
                      style: ondraText(14, weight: 500, color: s.ink),
                    ),
                    if (event.detail.isNotEmpty)
                      Text(
                        event.detail,
                        style: ondraText(12, color: s.ink60, height: 1.4),
                      ),
                  ],
                ),
              ),
              if (turn != null)
                Icon(
                  expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 18,
                  color: s.ink60,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
