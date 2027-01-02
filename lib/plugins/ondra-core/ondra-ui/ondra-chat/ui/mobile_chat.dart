part of 'ambient_rail.dart';

/// 主聊天和全屏功能页共用 ShellState，返回时不重新创建编辑器。
class _MobileChatHeader extends StatelessWidget {
  const _MobileChatHeader();

  // 横屏软键盘下和输入框共用同一个高度预算。
  static double heightFor(double height) =>
      height < 156 ? 0 : (ondraIsAndroid ? 80 : 56);

  @override
  Widget build(BuildContext context) {
    final shell = ShellScope.of(context);
    final s = OndraSkin.of(context);
    void open(VoidCallback action) {
      FocusManager.instance.primaryFocus?.unfocus();
      action();
    }

    Widget icon(String glyph, String label, VoidCallback? onTap) => GlyphButton(
      glyph: glyph,
      tooltip: OndraI18nScope.translate(context, label),
      onTap: onTap,
      glyphSize: 21,
      hitSize: 48,
      radius: 24,
      color: onTap == null ? s.ink25 : s.ink,
    );

    final history = OndraRegistry.byId('history') == null
        ? null
        : icon(
            Glyphs.navHistory,
            '历史对话',
            () => open(() => shell.openMobilePage('history')),
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!ondraIsAndroid)
            icon(
              Glyphs.railToggle,
              '打开导航',
              () => open(() => shell.sidebarOpen = true),
            )
          else
            // 即使历史模块缺席，两侧也各留 48，选中头像始终对齐屏幕中心。
            SizedBox(
              width: 48,
              child: _BoundChatContent(
                child: history ?? const SizedBox.shrink(),
              ),
            ),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                personaClient,
                if (ondraIsAndroid) androidPersonaSwitch,
              ]),
              builder: (context, _) => _MobilePersonas(
                current: ondraIsAndroid
                    ? androidPersonaSwitch.target ?? personaClient.chatPersona
                    : personaClient.chatPersona,
                packs: personaClient.packs,
              ),
            ),
          ),
          if (!ondraIsAndroid && history != null) history,
          ListenableBuilder(
            listenable: Listenable.merge([
              mobileStartupPending,
              dataMaintenance,
            ]),
            builder: (context, _) => icon(
              Glyphs.navNewChat,
              '新建对话',
              mobileStartupPending.value || dataMaintenance.locked
                  ? null
                  : () => open(chatClient.newConversation),
            ),
          ),
        ],
      ),
    );
  }
}

/// 选中头像后立即更换草稿。气泡、附件、状态等在历史绑定完成后才能展示。
class _BoundChatContent extends StatelessWidget {
  const _BoundChatContent({required this.child, this.background = false});
  final bool background;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!ondraIsAndroid) return child;
    return ListenableBuilder(
      listenable: Listenable.merge([
        androidPersonaSwitch,
        personaClient,
        if (background) mobileAppearances,
      ]),
      child: child,
      builder: (context, content) {
        if (androidPersonaSwitch.waitingForHistory) {
          return const SizedBox.shrink();
        }
        if (!background) return content!;
        return ChatBackground(
          layer: mobileAppearances.forRole(personaClient.chatPersona.id).chat,
          child: content!,
        );
      },
    );
  }
}

class _MobilePersonas extends StatelessWidget {
  const _MobilePersonas({required this.current, required this.packs});

  final OndraPersona current;
  final List<OndraPersona> packs;

  @override
  Widget build(BuildContext context) {
    if (ondraIsAndroid) {
      // 包被移除、内核还没重连时，旧会话仍应显示原来的主人。
      final ordered = packs.any((p) => p.id == current.id)
          ? packs
          : [current, ...packs];
      return _AndroidPersonaWheel(
        current: current,
        packs: ordered,
        onSwitch: (target) => _switchTo(context, target),
      );
    }
    final others = packs.where((pack) => pack.id != current.id);
    return LayoutBuilder(
      builder: (context, box) {
        final available = box.maxWidth - (others.isEmpty ? 0 : 48);
        return Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: available.clamp(48.0, double.infinity),
              ),
              child: _avatarButton(context, current, showName: available >= 80),
            ),
            if (others.isNotEmpty)
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final pack in others) _avatarButton(context, pack),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _avatarButton(
    BuildContext context,
    OndraPersona persona, {
    bool showName = false,
  }) {
    final s = OndraSkin.of(context);
    final selected = persona.id == current.id;
    final label = OndraI18nScope.translate(
      context,
      selected ? '查看{name}的状态面板' : '切换到{name}',
      {'name': persona.name},
    );
    void tap() {
      FocusManager.instance.primaryFocus?.unfocus();
      if (selected) {
        _showStatus(context);
      } else {
        _switchTo(context, persona);
      }
    }

    return Semantics(
      key: ValueKey(persona.id),
      button: true,
      selected: selected,
      label: label,
      onTap: tap,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: OndraPressable(
          onTap: tap,
          radius: 24,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 48,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? s.ink : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: MobilePersonaAvatar(persona: persona),
                  ),
                ),
              ),
              if (showName)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      persona.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ondraText(16, weight: 600, color: s.ink),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _switchTo(BuildContext context, OndraPersona target) async {
    if (ondraIsAndroid) {
      final error = await androidPersonaSwitch.select(target);
      if (error != null && context.mounted) {
        OndraToast.show(context, error, ok: false);
      }
      return;
    }
    if (chatClient.busy) {
      OndraToast.show(context, '请等当前回复结束后再切换角色');
      return;
    }
    if (mobileStartupPending.value ||
        dataMaintenance.locked ||
        chatClient.connecting ||
        personaClient.loading ||
        personaClient.selecting) {
      OndraToast.show(context, '正在准备对话，请稍后再切换角色');
      return;
    }

    try {
      // 与设置页共用停机、绑定角色历史、重新连接，保存期间也不能向旧角色发送。
      final result = await dataMaintenance.run(
        () => personaClient.switchTo(target.id),
      );
      if (!context.mounted) return;
      if (!result.ok) {
        OndraToast.show(context, result.message, ok: false);
      } else if (personaClient.chatPersona.id != target.id) {
        OndraToast.show(context, '切换未完成，请稍后重试', ok: false);
      } else if (!chatClient.connected) {
        OndraToast.show(
          context,
          t('已切换到{name}，暂时无法连接', {'name': target.name}),
          ok: false,
        );
      }
    } catch (_) {
      if (context.mounted) {
        OndraToast.show(context, '切换未完成，请稍后重试', ok: false);
      }
    }
  }

  Future<void> _showStatus(BuildContext context) {
    final s = OndraSkin.of(context);
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      clipBehavior: Clip.antiAlias,
      backgroundColor: s.rail,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        top: false,
        child: FractionallySizedBox(
          heightFactor: .9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const MobileChatStatus(),
              Positioned(
                top: 0,
                right: 4,
                child: GlyphButton(
                  glyph: Glyphs.close,
                  tooltip: t('关闭'),
                  onTap: () => Navigator.of(context).pop(),
                  hitSize: 48,
                  radius: 24,
                  glyphSize: 18,
                  color: s.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 头像和安卓状态栏共用同一套读数、用量和当前角色。
class MobileChatStatus extends StatelessWidget {
  const MobileChatStatus({super.key, this.headerAction, this.active = true});
  final bool active;
  final Widget? headerAction;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        personaClient,
        if (ondraIsAndroid) androidPersonaSwitch,
      ]),
      builder: (context, _) {
        if (ondraIsAndroid && androidPersonaSwitch.waitingForHistory) {
          return Center(
            child: Text(
              OndraI18nScope.translate(context, '切换到{name}…', {
                'name': androidPersonaSwitch.target!.name,
              }),
            ),
          );
        }
        return OndraStatusRail(
          // 角色真正切换后，连同旧读数、滚动位置和未完成的请求一起丢弃。
          key: ondraIsAndroid ? ValueKey(personaClient.chatPersona.id) : null,
          active: active,
          focusAmount: 1,
          headerAction: headerAction,
          usagePanel: OndraPanel(
            title: '对话用量',
            trailing: Flexible(
              child: Text(
                ondraPersonaName,
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ondraText(
                  OndraType.meta,
                  color: s.ink60,
                  height: 17 / 12,
                ),
              ),
            ),
            padding: const EdgeInsets.all(OndraLayout.cardPadding),
            child: const _UsageDock(),
          ),
        );
      },
    );
  }
}

/// 状态仅在准备期间或发生故障时显示，原始错误保留在可展开的详情里。
class _MobileConnection extends StatefulWidget {
  const _MobileConnection();

  @override
  State<_MobileConnection> createState() => _MobileConnectionState();
}

class _MobileConnectionState extends State<_MobileConnection> {
  bool _retrying = false;

  Future<void> _retry() async {
    if (_retrying || dataMaintenance.locked) return;
    setState(() => _retrying = true);
    try {
      if (ondraIsAndroid && personaClient.pendingPackChange) {
        final error = await androidPersonaSwitch.select(personaClient.active);
        if (error != null && mounted) {
          OndraToast.show(context, error, ok: false);
        }
      } else if (personaClient.pendingPackChange) {
        // 角色已保存但首次连接失败时，沿用切换流程以重新绑定历史并确认配置。
        await dataMaintenance.run(() async {});
      } else {
        await chatClient.connect();
      }
    } catch (_) {
      if (mounted) OndraToast.show(context, '重连失败，设置已保留', ok: false);
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        mobileStartupPending,
        chatClient,
        if (ondraIsAndroid) androidPersonaSwitch,
      ]),
      builder: (context, _) {
        if (demoMode) return const SizedBox.shrink();
        final error = chatClient.offlineReason;
        final waiting =
            mobileStartupPending.value ||
            chatClient.connecting ||
            _retrying ||
            (ondraIsAndroid && androidPersonaSwitch.pending);
        if (!waiting && (error == null || error.isEmpty)) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: waiting
              ? Semantics(
                  liveRegion: true,
                  child: Row(
                    children: [
                      // 安卓首启需要装配内核。静态指示点让等待期间的界面可以停帧。
                      if (ondraIsAndroid)
                        OndraStatusDot(color: s.ink45, size: 7)
                      else
                        SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: s.ink60,
                          ),
                        ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _retrying ? '正在重新连接' : '正在准备对话，可以先写草稿',
                          style: ondraText(13, color: s.ink60, height: 1.6),
                        ),
                      ),
                    ],
                  ),
                )
              : Row(
                  children: [
                    Expanded(
                      child: OndraPressable(
                        onTap: () => OndraDialog.show<void>(
                          context,
                          OndraDialog(
                            title: '连接详情',
                            content: SelectableText(
                              error!,
                              style: ondraText(14, color: s.ink80, height: 1.5),
                            ),
                            actions: const [OndraDialogButton(label: '关闭')],
                          ),
                        ),
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                '暂时无法连接',
                                style: ondraText(14, color: s.ink80),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Glyph(Glyphs.info, size: 15, color: s.ink60),
                          ],
                        ),
                      ),
                    ),
                    OndraSmallButton(label: '重连', onTap: _retry),
                    if (ondraCapabilities.modelApi) ...[
                      const SizedBox(width: 6),
                      OndraLinkButton(
                        label: '模型连接',
                        color: s.ink60,
                        fontSize: OndraType.body,
                        onTap: () => _openMobileSettings(context, ShellPane.modelApi),
                      ),
                    ],
                  ],
                ),
        );
      },
    );
  }
}

void _openMobileSettings(BuildContext context, ShellPane pane) {
  FocusManager.instance.primaryFocus?.unfocus();
  final shell = ShellScope.of(context);
  // 直接进入目标页会替换原来的设置栈，同时退出其中的网页白名单。
  if (ondraIsAndroid && browserClient.visible) browserClient.close();
  shell.settingsPane = pane;
  shell.settingsOpen = true;
}

/// 纯文字空态。输入法展开时让出可用高度。
class _MobileEmptyChat extends StatelessWidget {
  const _MobileEmptyChat();

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Align(
      alignment: const Alignment(0, -.18),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: personaClient,
              builder: (context, _) => Text(
                OndraI18nScope.translate(context, '嗨，我是{name}', {
                  'name': ondraPersonaName,
                }),
                textAlign: TextAlign.center,
                style: ondraText(
                  OndraType.pageTitle,
                  weight: OndraWeight.strong,
                  color: s.ink,
                  height: 28 / 20,
                ),
              ),
            ),
            const SizedBox(height: 9),
            Text(
              '今天想聊点什么？',
              textAlign: TextAlign.center,
              style: ondraText(
                OndraType.control,
                color: s.ink60,
                height: 1.6,
              ),
            ),
            if (ondraCapabilities.modelApi)
              OndraLinkButton(
                label: '模型连接',
                color: s.ink80,
                fontSize: 14,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                onTap: () => _openMobileSettings(context, ShellPane.modelApi),
              ),
            const _ModelWarmupStatus(),
          ],
        ),
      ),
    );
  }
}

class _MobileSendButton extends StatelessWidget {
  const _MobileSendButton({
    required this.stop,
    required this.enabled,
    required this.onTap,
  });
  final bool stop;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final label = t(stop ? '停止生成' : '发送');
    return Semantics(
      button: true,
      enabled: enabled,
      child: Tooltip(
        message: label,
        child: OndraPressable(
          radius: 24,
          onTap: enabled ? onTap : null,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: AnimatedContainer(
                duration: OndraMotion.durationOf(context, OndraMotion.snap),
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: enabled ? s.inverse : s.fill,
                ),
                child: stop
                    ? Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: s.surface,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      )
                    : Glyph(
                        Glyphs.arrowUp,
                        size: 22,
                        color: enabled ? s.surface : s.ink45,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
