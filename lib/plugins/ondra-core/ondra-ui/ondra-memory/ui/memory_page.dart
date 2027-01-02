import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../design/text_i18n.dart';

import '../../../../../design/dialog.dart';
import '../../../../../design/primitives.dart';
import 'memory_history.dart';
import 'memory_archive.dart';
import 'memory_chain.dart';
import 'memory_injection.dart';
import '../../contracts/memory_current.dart';
import 'memory_layout.dart';
import 'memory_model.dart';
import 'memory_source.dart';
import 'memory_types.dart';
import '../../ondra-status/ui/status_source.dart' show watchStatusRevisions;
import '../../ondra-status/ui/status_types.dart' show StatusRevision;
import '../../../../../design/form_factor.dart';
import '../../../../../design/motion.dart';
import '../../../../../design/page_frame.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/tokens.dart';

/// 取数入口。默认读本机记忆库；测试里换成空实现——
/// widget 测试跑在 fake_async 的时间轴上，在 `initState` 里起子进程会留下
/// 一个永不完成的定时器，整棵树销毁后测试框架会直接判失败。
typedef MemorySnapshotLoader = Future<MemorySnapshot> Function();

MemorySnapshotLoader memorySnapshotLoader = loadMemorySnapshot;
Stream<StatusRevision> Function() memoryRevisions = () =>
    watchStatusRevisions(memoryOnly: true);

/// 记忆星图：把记忆点画成神经元，把关联画成突触。
///
/// 这不是一张装饰插画——节点位置、强度、关联都来自 `ondra-memory` 插件的投影。
/// 插件还没接上时（[ _points ] 为空）显示空态，**不拿演示数据把版式撑起来**：
/// 一张看起来热闹但没有真实来源的图，比一张空图更糟。三条交互：
/// - 悬停节点：高亮它和它的一阶邻居，其余压暗；
/// - 点击节点：下方详情条显示这条记忆的类别、强度、关联与最近回想；
/// - 空闲时：连线上有缓慢移动的脉冲。它是**氛围动画**，不是活动指示——
///   内核目前没有对外暴露「正在回想」的事件流，接上之前这里不冒充状态。
class MemoryPage extends StatefulWidget {
  const MemoryPage({
    super.key,
    this.refreshInterval = const Duration(seconds: 12),
  });

  /// 非安卓端停留在本页时的重读间隔。
  final Duration refreshInterval;

  @override
  State<MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends State<MemoryPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );

  /// 系统「减少动态效果」或页面进入后台时停掉无限脉冲。
  ///
  /// 这段连线动画只是氛围，不是活动指示；只要页面在树上就每帧重绘
  /// CustomPainter 没有意义。开关与生命周期走同一个同步函数，避免暂停后
  /// 恢复时忘了重启、或开了减少动画又被 resume 偷偷拉起来。
  bool _motionDisabled = false;

  Timer? _refreshTimer;
  StreamSubscription<StatusRevision>? _watch;
  StatusRevision? _revision;
  bool _foreground = true;
  bool _loading = false;

  /// 首次读取是否已经回过话。没有这句时，加载中的第一帧会先显示
  /// 「还没有记忆点」的空态，数据到了再跳成星图，看起来像记忆丢了。
  bool _loaded = false;
  bool _dirty = false;

  /// 记忆点：从内核的 `memory_fact` / `memory_link` 读出来再排版，
  /// 坐标由 `memory_layout` 按 id 确定性算出，重绘不跳。
  List<MemoryPoint> _points = const <MemoryPoint>[];

  /// 最近一次读取的原始投影；「记忆链路」dialog 需要用它查一跳关联。
  MemorySnapshot? _snapshot;

  /// 读不到数据时的原因（库不存在 / 预览环境 / sqlite3 缺失）。
  /// 为空表示「读到了，只是真的没有记忆」。
  String? _note;

  int? _hovered;
  int _selected = 0;
  int _request = 0;
  String? _persona;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _persona = currentMemoryPersona;
    memoryScopeChanges.addListener(_personaChanged);
    if (ondraIsAndroid) {
      _listen();
    } else {
      _refreshTimer = Timer.periodic(widget.refreshInterval, (_) => _load());
      _load();
    }
  }

  void _listen() {
    _watch ??= memoryRevisions().listen((current) {
      if (current == _revision && !_dirty) return;
      _revision = current;
      _load();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = OndraMotion.disabled(context);
    if (disabled != _motionDisabled) {
      _motionDisabled = disabled;
      _syncPulse();
      return;
    }
    if (!disabled && !_pulse.isAnimating) _syncPulse();
  }

  void _syncPulse() {
    if (!mounted) return;
    if (_motionDisabled) {
      _pulse.stop();
      return;
    }
    if (!_pulse.isAnimating) _pulse.repeat();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      if (ondraIsAndroid) {
        _listen();
      } else {
        _load();
      }
      _syncPulse();
      return;
    }
    _watch?.cancel();
    _watch = null;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      _pulse.stop();
    }
  }

  void _personaChanged() {
    final next = currentMemoryPersona;
    if (next == _persona) return;
    setState(() {
      _persona = next;
      _points = const [];
      _snapshot = null;
      _selected = 0;
      _hovered = null;
      _note = null;
      _loaded = false;
    });
    _request++;
    _load();
  }

  Future<void> _load() async {
    if (ondraIsAndroid && _loading) {
      _dirty = true;
      return;
    }
    final request = ++_request;
    _loading = true;
    _dirty = false;
    try {
      final snapshot = await memorySnapshotLoader();
      if (!mounted || request != _request) return;
      setState(() {
        final previous = _points.isEmpty ? null : _points[_selected].record.id;
        _points = layoutMemoryPoints(snapshot);
        _snapshot = snapshot;
        _note = snapshot.note;
        _loaded = true;
        _hovered = null;
        _selected = math.max(
          0,
          _points.indexWhere((p) => p.record.id == previous),
        );
      });
    } finally {
      _loading = false;
      if (mounted && request == _request && !_loaded) {
        setState(() => _loaded = true);
      }
      if (mounted && _foreground && _dirty) _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    memoryScopeChanges.removeListener(_personaChanged);
    _watch?.cancel();
    _refreshTimer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  /// 命中测试：取光标 12px 内最近的节点。
  int? _hitTest(Offset local, Size size) {
    final rect = _NeuronPainter.plotRect(size);
    int? best;
    var bestDistance = 14.0;
    for (var i = 0; i < _points.length; i++) {
      final p = _points[i];
      final d =
          (Offset(rect.left + p.x * rect.width, rect.top + p.y * rect.height) -
                  local)
              .distance;
      if (d < bestDistance) {
        bestDistance = d;
        best = i;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final snapshot =
        _snapshot ??
        MemorySnapshot(
          facts: [for (final p in _points) p.record],
          links: const [],
          note: _note,
        );
    final timeline = OndraSmallButton(
      label: '召回时间线',
      filled: false,
      onTap: () => OndraDialog.show<void>(
        context,
        MemoryInjectionDialog(snapshot: snapshot, persona: _persona),
      ),
    );
    final archive = OndraSmallButton(
      label: '归档',
      filled: false,
      onTap: () => OndraDialog.show<void>(
        context,
        MemoryArchiveDialog(persona: _persona, onRestored: _load),
      ),
    );
    if (_points.isEmpty && !_loaded) {
      return _LoadingMemory(actions: [timeline, archive]);
    }
    if (_points.isEmpty) {
      return _EmptyMemory(note: _note, actions: [timeline, archive]);
    }

    final point = _points[_selected];

    return OndraPage(
      tone: OndraPageTone.canvas,
      title: '记忆星图',
      scroll: false,
      padding: OndraLayout.pageInsets,
      actions: [
        if (MediaQuery.sizeOf(context).width >= 460)
          Text(
            '${_points.length} 个记忆点',
            style: ondraText(
              OndraType.meta,
              color: s.ink45,
              height: 18 / 12,
            ),
          ),
        timeline,
        archive,
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, constraints.maxHeight);
                return MouseRegion(
                  cursor: _hovered == null
                      ? SystemMouseCursors.basic
                      : SystemMouseCursors.click,
                  onHover: (e) {
                    final hit = _hitTest(e.localPosition, size);
                    if (hit != _hovered) setState(() => _hovered = hit);
                  },
                  onExit: (_) {
                    if (_hovered != null) setState(() => _hovered = null);
                  },
                  child: GestureDetector(
                    onTapUp: (e) {
                      final hit = _hitTest(e.localPosition, size);
                      if (hit != null) setState(() => _selected = hit);
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(OndraRadius.xl),
                      child: Container(
                        decoration: BoxDecoration(
                          color: s.surface,
                          borderRadius: BorderRadius.circular(OndraRadius.xl),
                          border: Border.all(color: s.lineFaint),
                        ),
                        child: CustomPaint(
                          painter: _NeuronPainter(
                            points: _points,
                            phase: _pulse,
                            hovered: _hovered,
                            selected: _selected,
                            labelStyle: ondraText(11, color: s.ink80),
                            edgeColor: s.ink,
                          ),
                          size: Size.infinite,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: OndraLayout.rowGap),
          const _Legend(),
          const SizedBox(height: OndraLayout.rowGap),
          _MemoryDetail(
            point: point,
            links: point.links.length,
            onOpenChain: () {
              OndraDialog.show<void>(
                context,
                MemoryChainDialog(
                  snapshot: snapshot,
                  initialId: point.record.id,
                  persona: currentMemoryPersona,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Wrap(
      spacing: 16,
      runSpacing: 8,
      children: [
        for (final kind in MemoryKind.values)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: kind.color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(kind.label, style: ondraText(11, color: s.ink45)),
            ],
          ),
      ],
    );
  }
}

/// 详情条：选中记忆的名称、类别、强度、关联数与最近回想。
class _MemoryDetail extends StatelessWidget {
  const _MemoryDetail({
    required this.point,
    required this.links,
    required this.onOpenChain,
  });

  final MemoryPoint point;
  final int links;
  final VoidCallback onOpenChain;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return OndraPanel(
      padding: const EdgeInsets.all(OndraLayout.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: point.kind.color.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: point.kind.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: OndraSpace.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      point.record.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ondraText(
                        OndraType.title,
                        weight: OndraWeight.control,
                        color: s.ink,
                        height: 22 / 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${point.kind.label} · 关联 $links 条 · 强度 ${(point.strength * 100).round()}% · 回想 ${point.record.hits} 次',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ondraText(
                        OndraType.meta,
                        color: s.ink60,
                        height: 17 / 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (MediaQuery.sizeOf(context).width >= 700)
                Text(
                  point.recalledAt == '未回想'
                      ? '未回想'
                      : '最近回想 ${point.recalledAt}',
                  style: ondraText(
                    OndraType.meta,
                    color: s.ink45,
                    height: 17 / 12,
                  ),
                ),
            ],
          ),
          const SizedBox(height: OndraSpace.x3),
          Row(
            children: [
              OndraSmallButton(
                label: '记忆链路',
                onTap: onOpenChain,
              ),
              const SizedBox(width: OndraSpace.x2),
              OndraLinkButton(
                label: '来源与变更',
                color: s.ink60,
                onTap: () => OndraDialog.show<void>(
                  context,
                  MemoryHistoryDialog(
                    record: point.record,
                    persona: currentMemoryPersona,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 神经元画布。
///
/// 三层：突触（连线）→ 脉冲（沿线移动的点）→ 节点（辉光 + 环 + 核）。
/// 悬停时，命中节点与它的一阶邻居保持原亮度，其余整体压到 25%。
class _NeuronPainter extends CustomPainter {
  _NeuronPainter({
    required this.points,
    required this.phase,
    required this.hovered,
    required this.selected,
    required this.labelStyle,
    required this.edgeColor,
  }) : super(repaint: phase);

  final List<MemoryPoint> points;
  final Animation<double> phase;
  final int? hovered;
  final int selected;
  final TextStyle labelStyle;

  /// 突触颜色。四类节点各有一档灰，但**连线统一用正文黑**——若跟着节点上色，
  /// 浅灰节点的线会淡到看不见，图的骨架就散了。
  final Color edgeColor;

  /// 画布内缩，给节点辉光与边缘标签留出空间。
  static Rect plotRect(Size size) => Offset.zero & size;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = plotRect(size).deflate(2);
    Offset at(int i) => Offset(
      rect.left + points[i].x * rect.width,
      rect.top + points[i].y * rect.height,
    );

    final int focus = hovered ?? selected;
    final neighbours = <int>{focus, ...points[focus].links};

    // 1) 突触
    var edge = 0;
    for (var i = 0; i < points.length; i++) {
      for (final j in points[i].links) {
        if (j <= i) continue;
        final a = at(i);
        final b = at(j);
        final strength = (points[i].strength + points[j].strength) / 2;
        final dim =
            hovered != null &&
            !(neighbours.contains(i) && neighbours.contains(j));
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6 + strength * 0.9
          ..strokeCap = StrokeCap.round
          ..color = edgeColor.withValues(
            alpha: dim ? 0.04 : 0.08 + strength * 0.14,
          );
        final path = _synapse(a, b, edge);
        canvas.drawPath(path, paint);

        // 2) 脉冲
        if (!dim) {
          final t = (phase.value + edge * 0.137) % 1.0;
          final p = _pointOn(a, b, edge, t);
          canvas.drawCircle(
            p,
            1.7,
            Paint()..color = edgeColor.withValues(alpha: 0.45),
          );
        }
        edge++;
      }
    }

    // 3) 节点
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final center = at(i);
      final dim = hovered != null && !neighbours.contains(i);
      final alpha = dim ? 0.25 : 1.0;
      final radius = 3.4 + p.strength * 3.4;

      // 不再给节点叠径向辉光：发光属于别的品牌语言，而且 480 宽的
      // 星图里一圈光晕会让相邻节点糊在一起。选中态用描边环表达就够。
      if (i == selected || i == hovered) {
        canvas.drawCircle(
          center,
          radius + 5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = p.kind.color.withValues(alpha: 0.35),
        );
      }

      canvas.drawCircle(
        center,
        radius,
        Paint()..color = p.kind.color.withValues(alpha: alpha),
      );
      canvas.drawCircle(
        center,
        radius * 0.42,
        Paint()..color = Colors.white.withValues(alpha: alpha),
      );
    }

    // 4) 标签：只给强记忆与当前聚焦的点，避免 480 宽的画布被文字塞满。
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final show = i == hovered || i == selected || p.strength >= 0.83;
      if (!show) continue;
      final center = at(i);
      final dim = hovered != null && !neighbours.contains(i);
      final painter = TextPainter(
        text: TextSpan(
          text: p.label,
          style: labelStyle.copyWith(
            color: labelStyle.color!.withValues(alpha: dim ? 0.3 : 1),
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();

      final toLeft = p.x > 0.7;
      var dx = toLeft ? center.dx - 9 - painter.width : center.dx + 9;
      dx = dx.clamp(4.0, size.width - painter.width - 4);
      var dy = center.dy - painter.height / 2;
      dy = dy.clamp(2.0, size.height - painter.height - 2);
      painter.paint(canvas, Offset(dx, dy));
    }
  }

  /// 突触不是直线：控制点沿法线偏移，弯曲量由边的序号决定（同一张图每次一样）。
  Path _synapse(Offset a, Offset b, int seed) {
    final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    final d = b - a;
    final normal = Offset(-d.dy, d.dx);
    final len = normal.distance == 0 ? 1.0 : normal.distance;
    final bend = (math.sin(seed * 1.7) * 0.10 + 0.04) * d.distance;
    final control = mid + normal / len * bend;
    return Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo(control.dx, control.dy, b.dx, b.dy);
  }

  Offset _pointOn(Offset a, Offset b, int seed, double t) {
    final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    final d = b - a;
    final normal = Offset(-d.dy, d.dx);
    final len = normal.distance == 0 ? 1.0 : normal.distance;
    final bend = (math.sin(seed * 1.7) * 0.10 + 0.04) * d.distance;
    final control = mid + normal / len * bend;
    final u = 1 - t;
    return a * (u * u) + control * (2 * u * t) + b * (t * t);
  }

  @override
  bool shouldRepaint(covariant _NeuronPainter oldDelegate) =>
      oldDelegate.hovered != hovered ||
      oldDelegate.selected != selected ||
      oldDelegate.phase != phase;
}

/// 首次读取时的骨架：与加载后的星图页同结构（画布 + 图例 + 详情卡），
/// 这样数据到达时页面不会重排或跳动。
class _LoadingMemory extends StatelessWidget {
  const _LoadingMemory({required this.actions});

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return OndraPage(
      tone: OndraPageTone.canvas,
      title: '记忆星图',
      scroll: false,
      padding: OndraLayout.pageInsets,
      actions: actions,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: s.surface,
                borderRadius: BorderRadius.circular(OndraRadius.xl),
                border: Border.all(color: s.lineFaint),
              ),
              alignment: Alignment.center,
              child: const OndraSkeleton(width: 72, height: 72, radius: 36),
            ),
          ),
          const SizedBox(height: 12),
          const Row(
            children: [
              OndraSkeleton(width: 54, height: 10),
              SizedBox(width: 14),
              OndraSkeleton(width: 54, height: 10),
              SizedBox(width: 14),
              OndraSkeleton(width: 54, height: 10),
              SizedBox(width: 14),
              OndraSkeleton(width: 54, height: 10),
            ],
          ),
          const SizedBox(height: 12),
          const OndraPanel(
            padding: EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OndraSkeleton(height: 14),
                SizedBox(height: 8),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: .56,
                  child: OndraSkeleton(height: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 还没有记忆点时的空态。
///
/// 不摆示例节点：星图一旦画出来，用户会以为那就是自己的记忆。
/// 空态只说明「记忆从哪来」，并留出将来接 `ondra-memory` 投影的位置。
class _EmptyMemory extends StatelessWidget {
  const _EmptyMemory({this.note, required this.actions});

  final List<Widget> actions;

  /// 为什么没有点。为空表示「读到了，确实还没有记忆」。
  final String? note;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    // 两种空态给的信息完全不同：一种是「你还没跟她说值得记住的事」，
    // 另一种是「这个环境压根读不到库」。混成一句话会让人以为插件坏了。
    final why = note;
    final title = why == null ? '还没有记忆点' : '读不到记忆';
    final body = why ?? '聊过一段时间后，值得记住的事会出现在这里。';
    return OndraPage(
      tone: OndraPageTone.canvas,
      title: '记忆星图',
      actions: actions,
      // 关掉滚动：空态要占满可视高度才能垂直居中，否则 Center 会缩在标题下面，
      // 下面留一大片白。
      scroll: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: ondraText(
                  OndraType.title,
                  weight: OndraWeight.control,
                  color: s.ink,
                  height: 22 / 16,
                ),
              ),
              const SizedBox(height: OndraSpace.x2),
              Text(
                body,
                textAlign: TextAlign.center,
                style: ondraText(
                  OndraType.meta,
                  color: s.ink60,
                  height: 19 / 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
