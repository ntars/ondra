part of 'ambient_rail.dart';

/// 页码只决定轮盘停在哪里。滑过某一页时预览名字，停稳后才提交一次选择。
class _AndroidPersonaWheel extends StatefulWidget {
  const _AndroidPersonaWheel({
    required this.current,
    required this.packs,
    required this.onSwitch,
  });

  final OndraPersona current;
  final List<OndraPersona> packs;
  final Future<void> Function(OndraPersona) onSwitch;

  @override
  State<_AndroidPersonaWheel> createState() => _AndroidPersonaWheelState();
}

class _AndroidPersonaWheelState extends State<_AndroidPersonaWheel> {
  int get _currentIndex =>
      widget.packs.indexWhere((p) => p.id == widget.current.id);

  late final _pages = PageController(
    initialPage: _currentIndex,
    viewportFraction: 1 / 3,
    keepPage: false,
  );
  bool _dragged = false;

  double get _page => _pages.hasClients && _pages.position.hasContentDimensions
      ? (_pages.page ?? _currentIndex.toDouble()).clamp(
          0.0,
          widget.packs.length - 1.0,
        )
      : _currentIndex.toDouble();

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_AndroidPersonaWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.current.id != oldWidget.current.id ||
        widget.packs != oldWidget.packs) {
      _syncCurrent();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled && _dragged) {
      _dragged = false;
      _syncCurrent();
    }
  }

  // 角色列表重载、从设置绑定新会话或切换失败时，按实际归属校准。
  void _syncCurrent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pages.hasClients || _dragged) {
        return;
      }
      if (_pages.position.isScrollingNotifier.value ||
          (_page - _currentIndex).abs() > .001) {
        _moveTo(_currentIndex);
      }
    });
  }

  void _moveTo(int index) {
    if (OndraMotion.disabled(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  bool _scroll(ScrollNotification notice) {
    if (notice.depth != 0) return false;
    if ((notice is ScrollStartNotification && notice.dragDetails != null) ||
        (notice is ScrollUpdateNotification && notice.dragDetails != null)) {
      _dragged = true;
    } else if (notice is ScrollEndNotification && _dragged) {
      _dragged = false;
      final index = _page.round();
      if (index != _currentIndex) _choose(index);
    }
    return false;
  }

  Future<void> _choose(int index) async {
    if (!TickerMode.valuesOf(context).enabled) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (index == _currentIndex) {
      // 只允许打开已停稳、已绑定到聊天记录的角色。预览和切换中的名字不可编辑。
      final owner = widget.current;
      if (_dragged ||
          _pages.position.isScrollingNotifier.value ||
          androidPersonaSwitch.pending ||
          personaClient.chatPersona.id != owner.id ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (owner == OndraPersona.unknown) {
        OndraToast.show(context, '角色资料还没准备好，请稍后再试。', ok: false);
        return;
      }
      final settings = await showAndroidProfileCard(context);
      if (settings == true &&
          mounted &&
          !androidPersonaSwitch.pending &&
          personaClient.chatPersona.id == owner.id) {
        _openMobileSettings(context, ShellPane.persona);
      }
      return;
    }
    final target = widget.packs[index];
    _dragged = false;
    await widget.onSwitch(target);
    // 拒绝切换（如正在回复）时也要回到当前选中项。
    if (mounted) _syncCurrent();
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 186,
          height: 48,
          child: NotificationListener<ScrollNotification>(
            onNotification: _scroll,
            child: PageView.builder(
              controller: _pages,
              itemCount: widget.packs.length,
              allowImplicitScrolling: true,
              itemBuilder: _avatar,
            ),
          ),
        ),
        SizedBox(
          height: 24,
          child: AnimatedBuilder(
            animation: _pages,
            builder: (context, _) => _name(context, s),
          ),
        ),
      ],
    );
  }

  Widget _name(BuildContext context, OndraSkin s) {
    final pack = widget.packs[_page.round()];
    final switching = androidPersonaSwitch.target?.id == pack.id;
    return ExcludeSemantics(
      excluding: !switching,
      child: Semantics(
        liveRegion: switching,
        child: Text(
          switching
              ? OndraI18nScope.translate(context, '切换到{name}…', {
                  'name': pack.name,
                })
              : pack.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: ondraText(
            14,
            height: 1.25,
            weight: 600,
            color: switching ? s.ink60 : s.ink,
          ),
        ),
      ),
    );
  }

  Widget _avatar(BuildContext context, int index) {
    final pack = widget.packs[index];
    final selected = pack.id == widget.current.id;
    final canOpen = !selected || !androidPersonaSwitch.waitingForHistory;
    final label = OndraI18nScope.translate(
      context,
      selected && canOpen ? '查看{name}的资料' : '切换到{name}',
      {'name': pack.name},
    );
    void tap() => _choose(index);
    return Semantics(
      key: ValueKey(pack.id),
      button: true,
      selected: selected,
      enabled: canOpen,
      label: label,
      onTap: canOpen ? tap : null,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: OndraPressable(
          onTap: canOpen ? tap : null,
          radius: 24,
          tint: false,
          child: AnimatedBuilder(
            animation: _pages,
            child: ListenableBuilder(
              listenable: mobileAppearances,
              child: MobilePersonaAvatar(persona: pack, size: 38),
              builder: (context, avatar) {
                final skin = OndraSkin.of(context);
                final ring = mobileAppearances.ring(pack.id);
                return PersonaToneRing(
                  color: ring ?? (selected ? skin.ink45 : null),
                  child: avatar!,
                );
              },
            ),
            builder: (context, avatar) {
              final distance = (_page - index).abs().clamp(0.0, 1.0);
              return Center(
                child: Transform.scale(
                  scale: 1 - .24 * distance,
                  child: Opacity(
                    opacity: 1 - .38 * distance,
                    child: avatar,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
