import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../app/i18n.dart';
import '../../../../../app/kernel_status.dart';
import '../../../../../design/form_factor.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../ondra-chat/ui/chat_client.dart';
import '../../ondra-chat/ui/relationship_builder.dart';
import 'status_body.dart';
import 'status_types.dart';

/// 右栏：状态面板。
///
/// 这一栏以前是聊天，现在**锁死成状态面板**：不论左栏选中哪一项、中栏显示
/// 什么，右栏永远是「空谷现在怎么样」。聊天搬到了中栏（左栏第一项「聊天」），
/// 于是「说话」和「看它的状态」各有固定位置，不会因为切页而互相顶掉。
///
/// 它和中栏（沉浸时）那份 [StatusBody] 读的是**同一份** [StatusSnapshot]（同一个
/// `statusSnapshotLoader`），差别只有排版：这里常驻 280，用 [StatusBody] 的窄版；
/// 展开到沉浸时宽度过 420 自动回到宽版，所以「沉浸看状态」不是另一张页面。
///
/// 它**不自带宽度**，也不认识「开 / 关」：宽度轨道（0 ↔ 280 ↔ 整张纸）由外壳的
/// `_RailTrack` 用一条动画曲线驱动，这里只负责「给定多宽，就长什么样」。
class OndraStatusRail extends StatefulWidget {
  const OndraStatusRail({
    super.key,
    this.focusAmount = 0,
    this.usagePanel,
    this.headerAction,
    this.active = true,
  });

  final Widget? headerAction;

  /// 安卓底栏离开状态时为 false。首次进入前不查数据库，也不挂载卡片。
  final bool active;

  /// 对话用量随状态一起滚动，安卓放在全部读数之后。
  final Widget? usagePanel;

  /// 0 = 常驻第三栏，1 = 沉浸（这一栏就是整页）。
  ///
  /// 只驱动左分界线的淡出：铺满整页时它不是「第三栏」，左侧就不该有分界。
  final double focusAmount;

  /// 常驻宽度，同时是**排版宽度下限**（收窄途中按这个宽度布好，由外壳裁切）。
  static const double width = 280;

  /// 表头 48，与左栏第一项、中栏标题同一条基线。
  static const double headerHeight = 48;

  /// 超过这个宽度就回到宽版排版。420 是「窄版四格总数」还能不挤在一起的上限。
  static const double _wideThreshold = 420;

  /// 宽版的阅读限宽：超出的部分左右留白居中，不让文字横跨整页。
  static const double _readWidth = 640;

  @override
  State<OndraStatusRail> createState() => _OndraStatusRailState();
}

class _OndraStatusRailState extends State<OndraStatusRail>
    with WidgetsBindingObserver {
  StatusSnapshot? _snapshot;
  ChatClient? _client;
  int _request = 0;
  bool _loading = false;
  bool _dirty = false;
  StatusRevision? _revision;
  StreamSubscription<StatusRevision>? _watch;
  int _relationship = kernelStatus.relationship;

  bool get _visible =>
      widget.active &&
      (!ondraIsAndroid || (_watch != null && _revision != null));

  @override
  void initState() {
    super.initState();
    foregroundChat.addListener(_bind);
    if (ondraIsAndroid) WidgetsBinding.instance.addObserver(this);
    _bind();
  }

  void _bind() {
    _client?.removeListener(_onChatChanged);
    _client = chatClient..addListener(_onChatChanged);
    if (_snapshot != null) setState(() => _snapshot = null);
    _request++;
    if (ondraIsAndroid) {
      _updateWatch();
    } else {
      _load();
    }
  }

  @override
  void didUpdateWidget(OndraStatusRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (ondraIsAndroid && oldWidget.active != widget.active) _updateWatch();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _updateWatch();

  void _updateWatch() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (!widget.active ||
        (state != null && state != AppLifecycleState.resumed)) {
      _stopWatch();
      return;
    }
    if (_watch != null) return;
    kernelStatus.addListener(_onRelationship);
    _onRelationship();
    _watch = statusRevisions().listen(_onRevision);
  }

  void _stopWatch() {
    if (_watch == null) return;
    kernelStatus.removeListener(_onRelationship);
    _watch?.cancel();
    _watch = null;
  }

  void _onRelationship() {
    if (_relationship == kernelStatus.relationship) return;
    _relationship = kernelStatus.relationship;
    RelationshipBuilder.refresh();
  }

  void _onRevision(StatusRevision current) {
    // 每次订阅先收到当前版本，补上切页和退到后台期间错过的写入。
    final previous = _revision;
    _revision = current;
    if (previous == null || previous == current) {
      if (!_loading && (_snapshot == null || _dirty)) _load();
      return;
    }
    if (previous.database != null &&
        current.database != null &&
        previous.database != current.database) {
      RelationshipBuilder.refresh();
    }
    _refresh();
  }

  @override
  void dispose() {
    foregroundChat.removeListener(_bind);
    _client?.removeListener(_onChatChanged);
    _stopWatch();
    if (ondraIsAndroid) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onChatChanged() {
    // 用量与连接指示直接订阅聊天客户端。数据库有推送时只认提交事件。
    if (ondraIsAndroid && kernelStatus.available) return;
    if (!chatClient.busy) _refresh();
  }

  void _refresh() {
    if (!_visible || (ondraIsAndroid && _loading)) {
      _dirty = true;
      return;
    }
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    _loading = true;
    _dirty = false;
    try {
      final snapshot = await statusSnapshotLoader(
        revision: _revision,
        previous: _snapshot,
      );
      if (!mounted || request != _request) return;
      setState(() => _snapshot = snapshot);
    } finally {
      _loading = false;
      // 读库期间收到的多次更新合为一次，避免慢请求反过来覆盖新结果。
      if (mounted && _visible && _dirty) _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active && _snapshot == null && !_loading) {
      return const SizedBox.shrink();
    }
    final s = OndraSkin.of(context);

    return LayoutBuilder(
      builder: (context, box) {
        // 外壳给的是紧约束（宽度 = max(轨道宽度, 常驻宽度)），这里直接拿来排版。
        final width = box.maxWidth;
        final narrow = width < OndraStatusRail._wideThreshold;
        final usage = widget.usagePanel;
        final gap = SizedBox(height: narrow ? 10 : 12);
        final inset = ((width - OndraStatusRail._readWidth) / 2).clamp(
          0.0,
          1e6,
        );
        final side = inset + (narrow ? 12.0 : 16.0);

        return Container(
          decoration: BoxDecoration(
            // 右栏铺 `#f4f7fa`：纸面上这条浅灰是「第三栏」的底色，
            // 白面板浮在上面才看得出层次。
            color: s.rail,
            border: Border(
              left: BorderSide(
                color: s.divider.withValues(alpha: 1 - widget.focusAmount),
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 表头：标题 + 在线胶囊。右 54 = 折叠键 14 + 36 + 4（和聊天栏同一条
              // 预留），否则胶囊会被那颗按钮压住一半。
              SizedBox(
                height: OndraStatusRail.headerHeight,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: 16,
                    right: widget.headerAction == null ? 54 : 6,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          OndraI18nScope.translate(context, '状态面板'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ondraText(
                            widget.headerAction == null
                                ? OndraType.title
                                : OndraType.pageTitle,
                            weight: widget.headerAction == null
                                ? OndraWeight.control
                                : OndraWeight.strong,
                            color: s.ink,
                            height: widget.headerAction == null
                                ? 22 / 16
                                : 28 / 20,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedBuilder(
                        animation: chatClient,
                        builder: (context, _) =>
                            StatusLivePill(online: chatClient.connected),
                      ),
                      if (widget.headerAction case final action?) ...[
                        const SizedBox(width: 8),
                        action,
                      ],
                    ],
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(side, 4, side, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (usage != null && !ondraIsAndroid) ...[usage, gap],
                      StatusBody(snapshot: _snapshot, narrow: narrow),
                      if (usage != null && ondraIsAndroid) ...[gap, usage],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
