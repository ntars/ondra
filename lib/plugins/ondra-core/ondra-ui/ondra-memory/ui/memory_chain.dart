import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../design/dialog.dart';
import '../../../../../design/format.dart';
import '../../../../../design/glyph.dart';
import '../../../../../design/primitives.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../contracts/memory_current.dart';
import 'memory_event_model.dart';
import 'memory_history.dart';
import 'memory_model.dart';
import 'memory_source.dart';
import 'memory_types.dart';

typedef MemoryEventLoader = Future<MemoryEventSnapshot> Function({
  required List<String> visibleIds,
  String? personaId,
  String? dbPath,
  bool? eventAnnotationsEnabled,
});

/// 取数入口。默认读本机 `v_event_members` 只读视图；测试可注入 fake。
MemoryEventLoader memoryEventLoader = loadMemoryEventSnapshot;

/// 记忆链路：从一条记忆出发，只读串起
/// 来源原话 → 当前事实 → 事件阶段 / 关联记忆（含关联依据） → 回想状态。
///
/// 所有字段都来自记忆星图已读到的快照与 `loadMemoryHistory` 的只读查询；
/// 关联只说明两件事会一起被想起的强弱（`memory_link`），不证明因果。
/// 没有关联/没有原话时按真实空态展示，不造示例数据。
class MemoryChainDialog extends StatefulWidget {
  const MemoryChainDialog({
    super.key,
    required this.snapshot,
    required this.initialId,
    required this.persona,
    this.historyLoader,
    this.eventsLoader,
    this.inline = false,
  });

  final MemorySnapshot snapshot;
  final String initialId;
  final String? persona;

  /// 嵌入其他对话框时只画正文，不再套第二层 [OndraDialog]。
  /// 召回时间线从条目跳到链路就是在同一个弹窗里切换内容。
  final bool inline;

  /// 测试可注入；默认读本机只读版本/原话查询。
  final Future<List<MemoryVersion>> Function(String id)? historyLoader;

  /// 测试可注入；默认读本机只读事件成员/阶段视图。
  final MemoryEventLoader? eventsLoader;

  @override
  State<MemoryChainDialog> createState() => _MemoryChainDialogState();
}

class _MemoryChainDialogState extends State<MemoryChainDialog> {
  late String _selectedId = widget.initialId;
  final List<String> _trail = <String>[];
  final Map<String, Future<List<MemoryVersion>>> _histories = {};
  late final Future<MemoryEventSnapshot> _events;
  String? _sessionId;

  Future<List<MemoryVersion>> _historyFor(String id) => _histories.putIfAbsent(
    id,
    () => (widget.historyLoader ?? memoryHistoryLoader)(id),
  );

  @override
  void initState() {
    super.initState();
    _events = (widget.eventsLoader ?? memoryEventLoader)(
      visibleIds: [for (final fact in widget.snapshot.facts) fact.id],
      personaId: widget.persona,
    );
    _sessionId = currentMemorySessionId;
    memoryScopeChanges.addListener(_checkScope);
  }

  void _checkScope() {
    if (widget.persona == currentMemoryPersona &&
        _sessionId == currentMemorySessionId) {
      return;
    }
    memoryScopeChanges.removeListener(_checkScope);
    OndraDialog.close(context);
  }

  @override
  void dispose() {
    memoryScopeChanges.removeListener(_checkScope);
    super.dispose();
  }

  void _openNeighbour(MemoryRecord next) {
    if (next.id == _selectedId) return;
    setState(() {
      _trail.add(_selectedId);
      _selectedId = next.id;
    });
  }

  void _back() {
    if (_trail.isEmpty) return;
    setState(() => _selectedId = _trail.removeLast());
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final meta = ondraText(11, color: s.ink60, height: 1.5);
    MemoryRecord? record;
    for (final fact in widget.snapshot.facts) {
      if (fact.id == _selectedId) {
        record = fact;
        break;
      }
    }
    Widget shell({
      required Widget content,
      required List<Widget> actions,
      String? body,
    }) {
      if (widget.inline) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (body != null) ...[
              Text(body, style: meta),
              const SizedBox(height: 12),
            ],
            content,
            if (_trail.isNotEmpty) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: OndraLinkButton(
                  label: '返回上一条',
                  minHeight: 32,
                  onTap: _back,
                ),
              ),
            ],
          ],
        );
      }
      return OndraDialog(
        title: '记忆链路',
        width: 520,
        body: body,
        content: content,
        actions: actions,
      );
    }

    if (record == null) {
      return shell(
        content: Text('这条记忆已不可见。', style: meta),
        actions: const [OndraDialogButton(label: '关闭')],
      );
    }
    final current = record;
    final links = memoryChainLinks(widget.snapshot, current.id);
    return shell(
      body:
          '按本机只读视图展示：来源原话 → 当前记忆 → 事件阶段 / 关联记忆 → 回想状态。'
          '关联表示两件事会一起被想起的强弱，不等同因果。',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ChainStrip(linkCount: links.length, hits: current.hits),
          const SizedBox(height: 14),
          _ChainSection(
            title: '起点 · 来源原话',
            child: FutureBuilder<List<MemoryVersion>>(
              future: _historyFor(current.id),
              builder: (context, snapshot) => _sourceBody(context, snapshot),
            ),
          ),
          const SizedBox(height: 14),
          _ChainSection(
            title: '中间 · 当前记忆',
            child: _FactBody(record: current),
          ),
          const SizedBox(height: 14),
          _ChainSection(
            title: '事件阶段',
            child: FutureBuilder<MemoryEventSnapshot>(
              future: _events,
              builder: (context, snapshot) =>
                  _eventBody(context, snapshot, current),
            ),
          ),
          const SizedBox(height: 14),
          _ChainSection(
            title: '中间关联 · 关联记忆',
            child: links.isEmpty
                ? Text('这条记忆目前没有关联到别的记忆。', style: meta)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < links.length; i++) ...[
                        if (i > 0)
                          Divider(height: 1, thickness: 1, color: s.lineFaint),
                        _ChainLinkRow(
                          entry: links[i],
                          onTap: () => _openNeighbour(links[i].other),
                        ),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: 14),
          _ChainSection(
            title: '落点 · 回想',
            child: _RecallBody(record: current),
          ),
        ],
      ),
      actions: [
        if (_trail.isNotEmpty)
          OndraDialogButton(label: '返回上一条', closeAfter: false, onTap: _back),
        const OndraDialogButton(label: '关闭'),
      ],
    );
  }

  Widget _eventBody(
    BuildContext context,
    AsyncSnapshot<MemoryEventSnapshot> snapshot,
    MemoryRecord current,
  ) {
    final s = OndraSkin.of(context);
    final meta = ondraText(11, color: s.ink60, height: 1.5);
    if (snapshot.connectionState != ConnectionState.done) {
      return Text('正在读取事件阶段…', style: meta);
    }
    if (snapshot.hasError) {
      return Text('暂时读不到事件阶段；记忆与关联仍来自本机快照。', style: meta);
    }
    final events = snapshot.data ?? const MemoryEventSnapshot.empty();
    final member = events.byFact[current.id];
    final notes = <String>[
      if (events.note != null && events.note!.isNotEmpty) events.note!,
      if (events.annotationsNote != null && events.annotationsNote!.isNotEmpty)
        events.annotationsNote!,
    ];
    if (member == null) {
      if (events.note != null && events.note!.isNotEmpty) {
        return Text(notes.join(' '), style: meta);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('这条记忆没有登记事件成员/阶段。', style: meta),
          if (events.annotationsNote != null &&
              events.annotationsNote!.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(events.annotationsNote!, style: meta),
          ],
        ],
      );
    }
    final byId = <String, MemoryRecord>{
      for (final fact in widget.snapshot.facts) fact.id: fact,
    };
    final memberships = events.membersOf(current.id);
    final ordered = <MemoryEventMember>[
      member,
      for (final item in memberships)
        if (item.eventId != member.eventId) item,
    ];
    if (ordered.length == 1) {
      return _eventMembershipBody(
        context,
        events,
        byId,
        current,
        member,
        notes: notes,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (notes.isNotEmpty) ...[
          Text(notes.join(' '), style: meta),
          const SizedBox(height: 8),
        ],
        Text(
          '这条记忆同时属于 ${ordered.length} 个事件（主事件 + 其他 ${ordered.length - 1} 个）；各事件的阶段独立记录。',
          style: meta,
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < ordered.length; i++) ...[
          if (i > 0) ...[
            const SizedBox(height: 10),
            Divider(height: 1, thickness: 1, color: s.lineFaint),
            const SizedBox(height: 8),
          ],
          _eventMembershipBody(
            context,
            events,
            byId,
            current,
            ordered[i],
            label: i == 0 ? '主事件' : '其他事件',
            showVisibilityNote: false,
          ),
        ],
        const SizedBox(height: 6),
        Text('只展示当前角色可见快照内的事实；其他角色、已归档或已删除成员不读取。', style: meta),
      ],
    );
  }

  Widget _eventMembershipBody(
    BuildContext context,
    MemoryEventSnapshot events,
    Map<String, MemoryRecord> byId,
    MemoryRecord current,
    MemoryEventMember member, {
    String? label,
    List<String> notes = const [],
    bool showVisibilityNote = true,
  }) {
    final s = OndraSkin.of(context);
    final meta = ondraText(11, color: s.ink60, height: 1.5);
    final rawChain = events.byEvent[member.eventId] ?? [member];
    final chain = <(MemoryEventMember, MemoryRecord)>[
      for (final item in rawChain)
        if (byId[item.factId] case final record?) (item, record),
    ];
    if (!chain.any((entry) => entry.$1.factId == current.id)) {
      chain.add((member, current));
    }
    final position = chain.indexWhere((entry) => entry.$1.factId == current.id);
    final hidden = events.hiddenByEvent[member.eventId] ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (notes.isNotEmpty) ...[
          Text(notes.join(' '), style: meta),
          const SizedBox(height: 8),
        ],
        Text(
          label == null
              ? '事件 ${member.eventId}'
              : '$label · 事件 ${member.eventId}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: ondraText(11, weight: 500, color: s.ink80, height: 1.5),
        ),
        const SizedBox(height: 2),
        Text(
          '当前阶段：${memoryEventStageLabel(member.stage)}'
          '${position >= 0 ? ' · 第 ${position + 1} 位（当前可见）' : ''}'
          '${member.at != null ? ' · ${_stamp(member.at)}' : ''}',
          style: meta,
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < chain.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: s.lineFaint),
          _EventMemberRow(
            member: chain[i].$1,
            record: chain[i].$2,
            position: i + 1,
            current: chain[i].$1.factId == current.id,
            onTap: chain[i].$1.factId == current.id
                ? null
                : () => _openNeighbour(chain[i].$2),
          ),
        ],
        if (chain.length == 1) ...[
          const SizedBox(height: 4),
          Text('同事件目前没有其他可见成员。', style: meta),
        ],
        if (hidden > 0) ...[
          const SizedBox(height: 6),
          Text('同事件另有 $hidden 条成员不在当前可见记忆（已归档、删除或超出星图 64 条），不展开。', style: meta),
        ],
        if (showVisibilityNote) ...[
          const SizedBox(height: 6),
          Text('只展示当前角色可见快照内的事实；其他角色、已归档或已删除成员不读取。', style: meta),
        ],
      ],
    );
  }

  Widget _sourceBody(
    BuildContext context,
    AsyncSnapshot<List<MemoryVersion>> snapshot,
  ) {
    final s = OndraSkin.of(context);
    final meta = ondraText(11, color: s.ink60, height: 1.5);
    if (snapshot.connectionState != ConnectionState.done) {
      return Text('正在读取来源…', style: meta);
    }
    if (snapshot.hasError) {
      return Text('暂时读不到来源原话；当前记忆与关联仍来自本机快照。', style: meta);
    }
    final versions = snapshot.data ?? const <MemoryVersion>[];
    if (versions.isEmpty) {
      return Text('这条记忆已不可见，或没有可核对的来源记录。', style: meta);
    }
    final latest = versions.first;
    final sources = latest.sources;
    if (sources.isEmpty) {
      return Text('当前版本没有可核对的原话（共 ${versions.length} 个版本）。', style: meta);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('当前第 ${latest.version} 版 · ${sources.length} 条可核对原话', style: meta),
        for (final source in sources)
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
            decoration: BoxDecoration(
              color: s.fillFaint,
              borderRadius: BorderRadius.circular(OndraRadius.md),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    Text(_roleLabel(source.role), style: meta),
                    if (source.at != null) Text(_stamp(source.at), style: meta),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '“${source.quote}”',
                  style: ondraText(13, color: s.ink80, height: 1.55),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _EventMemberRow extends StatelessWidget {
  const _EventMemberRow({
    required this.member,
    required this.record,
    required this.position,
    required this.current,
    required this.onTap,
  });

  final MemoryEventMember member;
  final MemoryRecord record;
  final int position;
  final bool current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final meta = ondraText(11, color: s.ink60, height: 1.5);
    final summary = member.annotation == null
        ? ''
        : memoryEventAnnotationSummary(member.annotation!);
    final body = Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '$position · ${memoryEventStageLabel(member.stage)}',
                style: ondraText(
                  11,
                  weight: 500,
                  color: current ? s.ink : s.ink80,
                  height: 1.5,
                ),
              ),
              if (current) Text('当前', style: meta),
              if (member.at != null)
                Text(_stamp(member.at), style: ondraText(11, color: s.ink40)),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  record.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: ondraText(
                    13,
                    weight: current ? 500 : 400,
                    color: s.ink,
                    height: 18 / 13,
                  ),
                ),
              ),
              if (!current) ...[
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Glyph(Glyphs.chevronRight, size: 14, color: s.ink30),
                ),
              ],
            ],
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text('事件标注：$summary', style: meta),
          ],
        ],
      ),
    );
    if (onTap == null) return body;
    return OndraPressable(onTap: onTap, child: body);
  }
}

class _ChainStrip extends StatelessWidget {
  const _ChainStrip({required this.linkCount, required this.hits});

  final int linkCount;
  final int hits;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final style = ondraText(11, weight: 500, color: s.ink80, height: 1.5);
    Widget arrow() => Glyph(Glyphs.chevronRight, size: 12, color: s.ink25);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: s.fillFaint,
        borderRadius: BorderRadius.circular(OndraRadius.md),
        border: Border.all(color: s.lineFaint),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('起点 · 来源原话', style: style),
          arrow(),
          Text('当前记忆', style: style),
          arrow(),
          Text('关联 $linkCount 条', style: style),
          arrow(),
          Text('回想 $hits 次', style: style),
        ],
      ),
    );
  }
}

class _ChainSection extends StatelessWidget {
  const _ChainSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: ondraText(11, weight: 500, color: s.ink80, height: 1.5),
        ),
        const SizedBox(height: 5),
        child,
      ],
    );
  }
}

class _FactBody extends StatelessWidget {
  const _FactBody({required this.record});

  final MemoryRecord record;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final meta = ondraText(11, color: s.ink60, height: 1.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(record.text, style: ondraText(13.5, color: s.ink, height: 1.55)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 10,
          runSpacing: 4,
          children: [
            Text('类别 ${memoryKindOf(record.category).label}', style: meta),
            Text('显著度 ${record.salience.round()}', style: meta),
            if (record.revisions > 0)
              Text('修订 ${record.revisions} 次', style: meta),
            if (record.by.isNotEmpty)
              Text('最初署名 ${_byLabel(record.by)}', style: meta),
            if (record.createdAt != null)
              Text('记录于 ${_stamp(record.createdAt)}', style: meta),
          ],
        ),
      ],
    );
  }
}

class _ChainLinkRow extends StatelessWidget {
  const _ChainLinkRow({required this.entry, required this.onTap});

  final MemoryChainLink entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final link = entry.link;
    final flags = [
      if (link.approved) '人工保留',
      if (link.surreal) '不进检索',
      if (link.createdAt != null) '建于 ${_stamp(link.createdAt)}',
    ];
    return OndraPressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.other.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ondraText(
                      13,
                      weight: 500,
                      color: s.ink,
                      height: 18 / 13,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      '关联依据：${memoryRelationLabel(link.relation)}',
                      '权重 ${(link.weight.clamp(0, 1) * 100).round()}%',
                      '命中 ${link.hits} 次',
                      ...flags,
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ondraText(11, color: s.ink60, height: 15 / 11),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Glyph(Glyphs.chevronRight, size: 14, color: s.ink30),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecallBody extends StatelessWidget {
  const _RecallBody({required this.record});

  final MemoryRecord record;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final meta = ondraText(11, color: s.ink60, height: 1.5);
    return Wrap(
      spacing: 14,
      runSpacing: 5,
      children: [
        Text(
          record.lastHitAt == null ? '未回想' : '最近回想 ${_stamp(record.lastHitAt)}',
          style: meta,
        ),
        Text('命中 ${record.hits} 次', style: meta),
        Text('提到 ${record.timesSaid} 次', style: meta),
      ],
    );
  }
}

String _roleLabel(String role) => switch (role) {
  'user' => '你',
  'assistant' => '角色',
  'action' => '行动',
  _ => '工具',
};

String _byLabel(String by) => switch (by) {
  'user' => '你',
  'model' => '角色',
  'import' => '导入',
  'system' => '系统',
  _ => by,
};

String _stamp(DateTime? at) => at == null ? '—' : ondraTimestamp(at);
