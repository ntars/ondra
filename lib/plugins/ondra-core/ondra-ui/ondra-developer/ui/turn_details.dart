part of 'inspection_views.dart';

/// The same turn can be inspected below its reply or below a log event.
/// No navigator entry, modal or extra copy of the conversation is involved.
class ChatTurnDetails extends StatefulWidget {
  const ChatTurnDetails({super.key, required this.turn, this.onExpand});
  final InspectedTurn turn;
  final VoidCallback? onExpand;

  @override
  State<ChatTurnDetails> createState() => _ChatTurnDetailsState();
}

class _ChatTurnDetailsState extends State<ChatTurnDetails> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final turn = widget.turn;
    final info = [
      if (turn.firstVisible != null) '首段 ${_duration(turn.firstVisible)}',
      if (!turn.active) '总计 ${_duration(turn.elapsed)}',
      if (turn.failure != null) turn.blockedReason ?? turn.outcome,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          button: true,
          expanded: _expanded,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                if (!_expanded) widget.onExpand?.call();
                setState(() => _expanded = !_expanded);
                if (_expanded) _revealOpening(context);
              },
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: ondraIsMobile ? 44 : 32),
                child: Row(
                  children: [
                    Text(
                      '本轮详情',
                      style: ondraText(12, weight: 500, color: s.ink80),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        info,
                        textAlign: TextAlign.end,
                        style: ondraText(12, height: 1.4, color: s.ink60),
                      ),
                    ),
                    Icon(
                      _expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                      color: s.ink60,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_expanded) _TurnBody(turn),
      ],
    );
  }
}

class _TurnBody extends StatelessWidget {
  const _TurnBody(this.turn);
  final InspectedTurn turn;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final child in _turnDetails(turn))
        Padding(padding: const EdgeInsets.only(bottom: 8), child: child),
    ],
  );
}

String _outcome(InspectedTurn turn) {
  if (turn.blockedReason case final reason?) return '$reason，角色没有发出回复。';
  if (turn.failure != null) return '${turn.outcome} · ${turn.failure}';
  if (turn.active) return '正在处理。下方会随内核事件更新。';
  if (turn.outputChars != null) {
    return '本轮收到 ${turn.outputChars} 字，共 ${turn.bubbles} 段。';
  }
  return turn.outcome;
}

List<Widget> _turnDetails(InspectedTurn turn) {
  final reports = turn.reports;
  final modelCount = turn.parts('request').length;
  var index = 0;
  return [
    _Group(
      title: '#${turn.number}  ·  ${_stamp(turn.started)}',
      children: [
        _Hint(_outcome(turn)),
        _Readout('会话编号', turn.sessionId),
        _Readout('内核轮次', turn.kernelTurn),
        _Readout('输入', '${turn.inputChars} 字 · ${turn.attachments} 个附件'),
        _Readout('首段可见', _duration(turn.firstVisible)),
        _Readout('总耗时', turn.active ? '进行中' : _duration(turn.elapsed)),
      ],
    ),
    _Group(
      title: '处理过程',
      children: [
        for (final event in turn.events)
          _Readout(
            '+${_duration(event.elapsed)}',
            event.detail.isEmpty
                ? event.title
                : '${event.title} · ${event.detail}',
          ),
      ],
    ),
    if (reports.isEmpty) const _Hint('本轮尚无内核详情。未采集的环节不会用当前配置补算。'),
    if (reports.isNotEmpty && !turn.content)
      _Hint(
        '本轮仅保留摘要。如需核对文本，请在发送前到'
        '「${ondraIsAndroid ? '设置 → 对话偏好' : '设置 → 人设设定 → 对话'}」'
        '开启「仅下一轮记录文本」。',
      ),
    for (final (position, report) in reports.indexed)
      if (report['stage'] == 'request') ...[
        _Group(
          title: '${modelCount > 1 ? '第 ${++index} 次' : ''}模型请求',
          children: [
            _Readout('提供方', report['provider']),
            _Readout('请求模型', report['model']),
            if (turn.routeFor(report) case final route?)
              _Readout('网关转发到', route['model']),
            _Readout('系统提示词', '${report['systemChars'] ?? '—'} 字'),
            _Readout('提示词之后的消息', report['messages']),
            _Readout('本轮上下文', '${report['contextChars'] ?? '—'} 字'),
            _Readout('可用工具', report['tools']),
            _Readout('自主回忆工具', report['historyTool'] == true ? '已提供' : '未提供'),
          ],
        ),
        if (report['emotion'] case final Map axes)
          _Group(title: '请求时的情绪', children: _axes(axes)),
        if (report['memory'] case final Map memory)
          _memoryPlan(memory)
        else
          const _Hint('这次请求没有返回记忆筛选记录。'),
        if (report['recall'] case final String text when text.isNotEmpty)
          _textBlock('请求中的回忆片段', text, position),
        if (report['system'] case final String text when text.isNotEmpty)
          _textBlock('系统提示词', text, position),
        if (report['input'] case final String text when text.isNotEmpty)
          _textBlock('发给模型的消息', text, position),
      ] else if (report['stage'] == 'response') ...[
        _Group(
          title: '模型返回',
          children: [
            _Readout('处理时间', '${report['elapsed']} ms'),
            _Readout('返回正文', '${report['chars']} 字'),
            _Readout('结束原因', report['finish']),
            _Readout('补查历史', report['historyCall'] == true ? '模型提出补查' : '未提出'),
            if (report['inputTokens'] != null)
              _Readout('输入 tokens', report['inputTokens']),
            if (report['outputTokens'] != null)
              _Readout('输出 tokens', report['outputTokens']),
            if (report['cacheReadTokens'] != null)
              _Readout('缓存读取', report['cacheReadTokens']),
            if (report['cacheWriteTokens'] != null)
              _Readout('缓存写入', report['cacheWriteTokens']),
          ],
        ),
        if (report['raw'] case final String text when text.isNotEmpty)
          _textBlock('模型原始回复', text, position),
      ] else if (report['stage'] == 'filter') ...[
        _Group(
          title: '回复过滤',
          children: [
            _Readout('关系标识', report['relation']),
            if (report['limit'] != null)
              _Readout('长度上限', '${report['limit']} 字'),
            _Readout('正文长度', '${report['before']} → ${report['after']} 字'),
            if (report['elapsed'] case final num elapsed)
              _Readout('过滤耗时', '$elapsed ms'),
            if (report['hardCut'] == true) const _Readout('超长处理', '达到长度上限，已截断'),
            if (report['steps'] case final List steps)
              for (final step in steps.whereType<Map>()) _step(step),
            if (report['regenerate'] == true)
              const _Readout('二次评审', '过滤已终止本轮，未执行')
            else if (position + 1 == reports.length ||
                reports[position + 1]['stage'] != 'review')
              _Readout('二次评审', turn.active ? '等待结果' : null),
          ],
        ),
        if (report['beforeText'] case final String text when text.isNotEmpty)
          _textBlock('过滤前', text, position),
        if (report['afterText'] case final String text)
          if (text.isEmpty)
            const _Hint('过滤后正文为空。')
          else
            _textBlock('过滤后', text, position),
      ] else if (report['stage'] == 'review')
        _Group(
          title: '二次评审',
          children: [
            _Readout('结果', reviewLabel(report)),
            if (report['score'] case final num score) _Readout('评分', score),
            if (report['round'] case final int round
                when report['score'] != null)
              _Readout('评审轮数', round),
          ],
        ),
    if (turn.content)
      const _Hint('这里展示内核交给模型适配器的文本片段。过长内容会截断，不记录附件数据、工具参数或模型内部推理。'),
  ];
}

Widget _step(Map step) {
  final hits = step['hits'];
  final reasons = hits is List
      ? hits
            .map(
              (hit) => switch (hit) {
                'label-statement' => '直接陈述情绪标签',
                'axis-number' => '直接汇报情绪数值',
                _ => '$hit',
              },
            )
            .join('、')
      : '';
  final delta = '${step['before']} → ${step['after']} 字';
  return _Readout(
    inspectionFilterLabels[step['step']] ?? '${step['step']}',
    reasons.isNotEmpty
        ? '$delta · $reasons'
        : step['before'] == step['after']
        ? '未改动'
        : delta,
  );
}

Widget _memoryPlan(Map memory) => _Group(
  title: '记忆与上下文筛选',
  children: [
    _Readout(
      '可用字数',
      '已用 ${memory['used'] ?? '—'} / ${memory['budget'] ?? '—'}',
    ),
    _Readout('选入的各类条目', memory['entries']),
    _Readout('已出现，跳过', memory['suppressed']),
    _Readout('未装入', memory['dropped']),
    _Readout('其中选入的回忆', memory['recallItems']),
    _Readout(
      '回忆去重 / 未装入',
      '${memory['recallSuppressed']} / ${memory['recallDropped']}',
    ),
    _Readout('核对回忆正文', switch (memory['inRequest']) {
      true => '已在模型请求中找到',
      false => '请求中未匹配到完整片段',
      _ => memory['recallItems'] == 0 ? '没有选入回忆' : '没有可核对的片段',
    }),
  ],
);
