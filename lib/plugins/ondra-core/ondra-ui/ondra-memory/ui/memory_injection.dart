import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../design/dialog.dart';
import '../../../../../design/format.dart';
import '../../../../../design/glyph.dart';
import '../../../../../design/primitives.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../contracts/memory_current.dart';
import 'memory_chain.dart';
import 'memory_injection_model.dart';
import 'memory_injection_source.dart';
import 'memory_types.dart';

/// 取数入口。默认读本机 `ondra-code.log` 的 `inject.*` 记账；测试可注入 fake。
typedef MemoryInjectionLoader = Future<MemoryInjectionTimeline> Function();
MemoryInjectionLoader memoryInjectionLoader = loadMemoryInjectionLog;

/// 召回时间线：按本机插件日志的注入记账，只读列出每一轮实际选入/未装入的记忆，
/// 并允许从条目跳回对应事实的「记忆链路」。
///
/// 新格式日志带 `session` / `persona` 标识，按当前角色与会话严格归属；
/// 旧格式没有这两个字段，只能按当前星图可见事实过滤并明确标注。
class MemoryInjectionDialog extends StatefulWidget {
  const MemoryInjectionDialog({
    super.key,
    required this.snapshot,
    required this.persona,
    this.sessionId,
    this.loader,
  });

  final MemorySnapshot snapshot;
  final String? persona;

  /// 测试可注入固定会话 id；为空时跟随当前会话，切换会话自动重新读取时间线。
  final String? sessionId;
  final MemoryInjectionLoader? loader;

  @override
  State<MemoryInjectionDialog> createState() => _MemoryInjectionDialogState();
}

class _MemoryInjectionDialogState extends State<MemoryInjectionDialog> {
  MemoryInjectionTimeline? _timeline;
  String? _error;
  bool _loading = true;
  bool _expandedInitialised = false;
  final Set<int> _expanded = <int>{};

  /// 当前在同一层对话框里查看链路的事实；null 表示还在时间线列表。
  MemoryRecord? _chain;
  String? _sessionId;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _sessionId = widget.sessionId ?? currentMemorySessionId;
    memoryScopeChanges.addListener(_scopeChanged);
    _load();
  }

  void _scopeChanged() {
    if (widget.persona != currentMemoryPersona) {
      memoryScopeChanges.removeListener(_scopeChanged);
      OndraDialog.close(context);
      return;
    }
    if (widget.sessionId != null) return;
    final next = currentMemorySessionId;
    if (next == _sessionId) return;
    setState(() {
      _sessionId = next;
      _timeline = null;
      _loading = true;
      _error = null;
      _expandedInitialised = false;
      _expanded.clear();
    });
    _load();
  }

  @override
  void dispose() {
    memoryScopeChanges.removeListener(_scopeChanged);
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final timeline = await (widget.loader ?? memoryInjectionLoader)();
      if (!mounted || request != _request) return;
      setState(() {
        _timeline = timeline;
        _loading = false;
        _error = null;
        if (!_expandedInitialised) {
          _expandedInitialised = true;
          if (timeline.turns.isNotEmpty) _expanded.add(0);
        }
      });
    } on Object catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = '暂时读不到召回时间线：$error';
      });
    }
  }

  void _toggle(int index) {
    setState(() {
      if (!_expanded.remove(index)) _expanded.add(index);
    });
  }

  void _openChain(MemoryRecord fact) {
    // 不叠第二层弹窗：同一条对话框内切到链路，左上角的返回回到时间线。
    setState(() => _chain = fact);
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final meta = ondraText(OndraType.meta, color: s.ink60, height: 1.5);
    final chain = _chain;
    if (chain != null) {
      return OndraDialog(
        title: '记忆链路',
        width: 560,
        content: MemoryChainDialog(
          inline: true,
          snapshot: widget.snapshot,
          initialId: chain.id,
          persona: widget.persona,
        ),
        actions: [
          OndraDialogButton(
            label: '返回时间线',
            closeAfter: false,
            onTap: () => setState(() => _chain = null),
          ),
          const OndraDialogButton(label: '关闭'),
        ],
      );
    }
    final timeline = _timeline;
    final view = timeline == null
        ? null
        : projectInjectionTimeline(
            timeline,
            widget.snapshot,
            personaId: widget.persona,
            sessionId: _sessionId,
          );
    return OndraDialog(
      title: '召回时间线',
      width: 560,
      body:
          '来源：~/.ondra/logs/ondra-code.log 的 inject.* 记账（只读，最多最近 50 轮）。'
          '新格式日志按当前角色与会话严格归属；旧格式只展开能对应当前星图可见记忆的条目。',
      content: _loading
          ? Text('正在读取本机日志…', style: meta)
          : _error != null
          ? Text(_error!, style: meta)
          : _body(context, view!),
      actions: const [OndraDialogButton(label: '关闭')],
    );
  }

  Widget _body(BuildContext context, MemoryInjectionTimelineView view) {
    final s = OndraSkin.of(context);
    final meta = ondraText(OndraType.meta, color: s.ink60, height: 1.5);
    final rawTurns = _timeline?.turns.length ?? 0;
    if (view.turns.isEmpty) {
      if (rawTurns > 0) {
        final reasons = <String>[
          if (view.hiddenOtherPersona > 0)
            '有 ${view.hiddenOtherPersona} 轮属于其他角色或当前角色未就绪',
          if (view.hiddenOtherSession > 0)
            '有 ${view.hiddenOtherSession} 轮属于同角色其他会话',
          if (view.unattributedTurns > 0)
            '有 ${view.unattributedTurns} 轮缺少 session/persona 值',
          if (view.hiddenTurns > 0) '没有一条能对应当前角色的可见记忆',
        ];
        if (reasons.isNotEmpty) {
          return Text(
            '日志里有 $rawTurns 轮注入记录，但${reasons.join('，')}。',
            style: meta,
          );
        }
      }
      return Text(
        view.note != null && view.note!.isNotEmpty
            ? view.note!
            : '本机插件日志里还没有记忆注入记录。',
        style: meta,
      );
    }
    final notes = <String>[
      if (view.note != null && view.note!.isNotEmpty) view.note!,
      if (view.legacyTurns > 0)
        '其中 ${view.legacyTurns} 轮来自旧格式日志（没有 session/persona 字段），'
            '只能按当前可见记忆过滤，不能确认属于当前角色/会话。',
      if (view.unattributedTurns > 0)
        '日志里有 ${view.unattributedTurns} 轮写了 session/persona 但值缺失，无法严格归属，已隐藏。',
      if (view.hiddenOtherPersona > 0)
        '已隐藏 ${view.hiddenOtherPersona} 轮属于其他角色或角色未就绪的注入记录。',
      if (view.hiddenOtherSession > 0)
        '已隐藏 ${view.hiddenOtherSession} 轮属于同角色其他会话的注入记录。',
      if (view.hiddenTurns > 0)
        '已隐藏 ${view.hiddenTurns} 轮旧格式记录（无法对应当前角色的可见记忆）。',
      if (view.sessionUnfiltered) '当前会话尚未就绪：以下只按角色归属，未按会话收窄。',
      if (view.truncated) '日志只读了尾部，且最多显示最近 50 次注入。',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (notes.isNotEmpty) ...[
          Text(notes.join(' '), style: meta),
          const SizedBox(height: 8),
        ],
        for (var i = 0; i < view.turns.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _InjectionTurnCard(
            view: view.turns[i],
            expanded: _expanded.contains(i),
            onToggle: () => _toggle(i),
            onOpenChain: _openChain,
          ),
        ],
      ],
    );
  }
}

class _InjectionTurnCard extends StatelessWidget {
  const _InjectionTurnCard({
    required this.view,
    required this.expanded,
    required this.onToggle,
    required this.onOpenChain,
  });

  final MemoryInjectionTurnView view;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<MemoryRecord> onOpenChain;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final turn = view.turn;
    final meta = ondraText(OndraType.meta, color: s.ink60, height: 1.5);
    final visible = view.selected.length + view.dropped.length;
    final summary = [
      '日志选入 ${turn.entries} 条',
      '未装入 ${turn.dropped} 条',
      '当前可见 $visible 条',
      if (turn.overBudget) '超出预算',
    ].join(' · ');
    return Container(
      decoration: BoxDecoration(
        color: s.fillFaint,
        borderRadius: BorderRadius.circular(OndraRadius.lg),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OndraPressable(
            onTap: onToggle,
            radius: OndraRadius.lg,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _stamp(turn.at),
                          style: ondraText(
                            OndraType.body,
                            weight: OndraWeight.control,
                            color: s.ink,
                            height: 18 / 13,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(summary, style: meta),
                        const SizedBox(height: 2),
                        Text(
                          turn.hasAttributionFields
                              ? '会话 ${turn.sessionId ?? '未记录'} · 角色 ${turn.personaId ?? '未记录'}'
                              : '旧格式（无角色/会话字段，按可见记忆过滤）',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: ondraText(
                            OndraType.caption,
                            color: s.ink40,
                            height: 16 / 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Glyph(
                      expanded ? Glyphs.chevronDown : Glyphs.chevronRight,
                      size: 16,
                      color: s.ink45,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Divider(height: 1, thickness: 1, color: s.lineFaint),
                  const SizedBox(height: 8),
                  Text(
                    '预算已用 ${turn.usedChars} / ${turn.budgetChars} 字',
                    style: meta,
                  ),
                  if (turn.segments.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(_segmentSummary(turn), style: meta),
                  ],
                  if (view.hiddenSelected + view.hiddenDropped > 0) ...[
                    const SizedBox(height: 3),
                    Text(
                      '另有 ${view.hiddenSelected + view.hiddenDropped} 条不在当前角色可见记忆'
                      '（已归档/删除/超出星图/其他角色），不展开。',
                      style: meta,
                    ),
                  ],
                  if (view.selected.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _Subhead('选入（当前可见 ${view.selected.length} 条）'),
                    const SizedBox(height: 2),
                    for (final item in view.selected)
                      _SelectedRow(
                        item: item,
                        onTap: () => onOpenChain(item.fact),
                      ),
                  ],
                  if (view.dropped.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _Subhead('未装入（当前可见 ${view.dropped.length} 条）'),
                    const SizedBox(height: 2),
                    for (final item in view.dropped)
                      _DroppedRow(
                        item: item,
                        onTap: () => onOpenChain(item.fact),
                      ),
                  ],
                  if (view.selected.isEmpty && view.dropped.isEmpty)
                    Text('这一轮的日志明细对应当前记忆为空。', style: meta),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _segmentSummary(MemoryInjectionTurn turn) {
    final parts = <String>[];
    for (final segment in turn.segments) {
      if (segment.items == 0 && segment.dropped == 0) continue;
      final suffix = [
        if (segment.dropped > 0) '另 ${segment.dropped} 条未展开',
        if (segment.core) '核心段',
      ];
      parts.add(
        '${injectionBlockLabel(segment.id)} ${segment.items} 条 / ${segment.chars} 字'
        '${suffix.isEmpty ? '' : '（${suffix.join('，')}）'}',
      );
    }
    return parts.isEmpty ? '日志分段：本轮没有装入任何注入块' : '日志分段：${parts.join('；')}';
  }
}

class _Subhead extends StatelessWidget {
  const _Subhead(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Text(
      text,
      style: ondraText(
        OndraType.meta,
        weight: OndraWeight.control,
        color: s.ink80,
        height: 1.5,
      ),
    );
  }
}

class _SelectedRow extends StatelessWidget {
  const _SelectedRow({required this.item, required this.onTap});
  final MemoryInjectionSelected item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final entry = item.entry;
    return OndraPressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.fact.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ondraText(
                      OndraType.body,
                      weight: OndraWeight.control,
                      color: s.ink,
                      height: 19 / 13,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '命中块：${injectionBlockLabel(entry.block)} · 来源：${injectionLibLabel(entry.lib)}'
                    ' · 署名：${injectionByLabel(entry.by)} · ${entry.chars} 字'
                    ' · ${entry.scoringLabel}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: ondraText(
                      OndraType.caption,
                      color: s.ink60,
                      height: 16 / 11,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '打分与召回路径：${entry.pathDetailLabel}',
                    style: ondraText(
                      OndraType.caption,
                      color: s.ink45,
                      height: 16 / 11,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Glyph(Glyphs.chevronRight, size: 14, color: s.ink25),
          ],
        ),
      ),
    );
  }
}

class _DroppedRow extends StatelessWidget {
  const _DroppedRow({required this.item, required this.onTap});
  final MemoryInjectionIgnored item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final drop = item.drop;
    return OndraPressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.fact.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ondraText(
                      OndraType.body,
                      weight: OndraWeight.control,
                      color: s.ink,
                      height: 19 / 13,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '未装入原因：${injectionDropReasonLabel(drop.reason)} · 命中块：${injectionBlockLabel(drop.block)}'
                    ' · ${drop.chars} 字 · ${drop.scoringLabel}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: ondraText(
                      OndraType.caption,
                      color: s.ink60,
                      height: 16 / 11,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '打分与召回路径：${drop.pathDetailLabel}',
                    style: ondraText(
                      OndraType.caption,
                      color: s.ink45,
                      height: 16 / 11,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Glyph(Glyphs.chevronRight, size: 14, color: s.ink25),
          ],
        ),
      ),
    );
  }
}

String _stamp(DateTime? at) =>
    at == null ? '时间未记录' : ondraTimestamp(at, seconds: true);
