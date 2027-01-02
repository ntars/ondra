part of 'plugins_page.dart';

enum _ExtensionTab {
  features('功能扩展'),
  connections('外部连接'),
  management('高级管理');

  const _ExtensionTab(this.label);
  final String label;
}

/// 只描述用户入口。参数、默认值与读写仍由 pluginConfigCatalog 和原有编辑器负责。
class _Feature {
  const _Feature(
    this.group,
    this.icon,
    this.summary, {
    this.title,
    this.keywords = '',
  }) : tab = _ExtensionTab.features;

  const _Feature.connection(
    this.icon,
    this.summary, {
    required this.title,
    this.keywords = '',
  }) : group = '消息平台',
       tab = _ExtensionTab.connections;

  final _ExtensionTab tab;
  final String group;
  final IconData icon;
  final String summary;
  final String? title;
  final String keywords;
}

// 这两个可选接入由装配层授权，没有单独的参数表单。
const _desktopIntegrations = {'computer-use', 'desktop-mcp', 'agent-desktop'};

const _features = <String, _Feature>{
  'ondra-daily-life': _Feature(
    '常用功能',
    Icons.calendar_today_outlined,
    '按当前角色的生活表活动，关闭后仍可主动联系',
    title: '每日生活',
    keywords: '日程 周计划 日历',
  ),
  'ondra-rhythm': _Feature(
    '常用功能',
    Icons.forum_outlined,
    '连发等待、回复分条与消息间隔',
    keywords: '分段 多条 连续发送 合并 消息间隔 打字速度 慢一点',
  ),
  'ondra-oral': _Feature(
    '常用功能',
    Icons.record_voice_over_outlined,
    '调整口癖、语气词和未说完的句子',
    title: '说话习惯',
    keywords: '语气 口语化 口头禅',
  ),
  'ondra-emotion': _Feature(
    '常用功能',
    Icons.sentiment_satisfied_alt_outlined,
    '调整情绪的表达强度与动作',
    keywords: '表情 表达门槛 含蓄 外显',
  ),
  'ondra-persona-vars': _Feature(
    '常用功能',
    Icons.badge_outlined,
    '设置角色怎么称呼你，以及个性表达的强度',
    title: '称呼与个性',
    keywords: '昵称 人设 叫我 怎么称呼我',
  ),
  'ondra-proactive-gate': _Feature(
    '主动联系',
    Icons.notifications_paused_outlined,
    '控制全部主动消息，包括到期承诺提醒',
  ),
  'ondra-proactive-quota': _Feature(
    '主动联系',
    Icons.schedule_outlined,
    '设置每天最多联系几次以及两次之间的间隔',
  ),
  'ondra-proactive-reason': _Feature(
    '主动联系',
    Icons.topic_outlined,
    '主动找话题聊天，关闭后仍可提醒到期承诺',
  ),
  'ondra-diary': _Feature(
    '日常生活',
    Icons.auto_stories_outlined,
    '记录聊天原文，关闭后仍可查看已有日记',
    title: '日记',
  ),
  'ondra-life-rhythm': _Feature(
    '日常生活',
    Icons.bedtime_outlined,
    '安排休息时段和日常活动间隔',
    keywords: '睡觉 睡眠 起床',
  ),
  'ondra-first-meet': _Feature(
    '角色与表达',
    Icons.waving_hand_outlined,
    '从陌生人开始认识，关闭后保留已有进度',
    keywords: '初见 开场白',
  ),
  'ondra-worldbook': _Feature(
    '角色与表达',
    Icons.menu_book_outlined,
    '选择角色使用的世界观与背景资料',
    keywords: '设定',
  ),
  'ondra-filter-chain': _Feature(
    '角色与表达',
    Icons.tune_rounded,
    '减少客服套话、旁白和过于正式的称呼',
    keywords: '去掉括号 去除旁白 敬语',
  ),
  'ondra-lexicon': _Feature('角色与表达', Icons.textsms_outlined, '选择是否参考你最近的用词和语气'),
  'ondra-memory-recall': _Feature(
    '记忆与提醒',
    Icons.history_rounded,
    '允许或限制对已归档记忆的引用',
    keywords: '回忆',
  ),
  'ondra-memory-extract': _Feature(
    '记忆与提醒',
    Icons.notes_rounded,
    '限制每轮提炼的记忆条数和单条字数',
  ),
  'ondra-memory-humanlike': _Feature(
    '记忆与提醒',
    Icons.hub_outlined,
    '调整回忆时联想到其他记忆的范围',
  ),
  'ondra-memory-prospective': _Feature(
    '记忆与提醒',
    Icons.event_available_outlined,
    '调整提前提醒时间与过期保留天数',
  ),
  'ondra-tts': _Feature(
    '语音与模型',
    Icons.volume_up_outlined,
    '设置合成服务、发音人与音量',
    keywords: '声音 配音',
  ),
  'ondra-asr': _Feature(
    '语音与模型',
    Icons.mic_none_rounded,
    '选择本地识别或云端转写',
    keywords: '听写 语音转文字',
  ),
  'ondra-vision': _Feature(
    '语音与模型',
    Icons.visibility_outlined,
    '启用图像识别，同时允许插件按需读取当前窗口',
    keywords: '识图 图片理解',
  ),
  'magpie-llamacpp': _Feature(
    '语音与模型',
    Icons.memory_outlined,
    '选择本机上的 GGUF 模型与目录',
    keywords: '离线',
  ),
  'bot-qq': _Feature.connection(
    Icons.chat_bubble_outline_rounded,
    '通过 OneBot 接入 QQ 机器人',
    title: 'QQ',
  ),
  'bot-wechat-claw': _Feature.connection(
    Icons.forum_outlined,
    '使用本机微信桥接服务收发消息',
    title: '微信',
  ),
  'bot-wecom': _Feature.connection(
    Icons.business_outlined,
    '配置企业应用和消息回调',
    title: '企业微信',
  ),
  'bot-feishu': _Feature.connection(
    Icons.send_outlined,
    '配置飞书机器人和事件订阅',
    title: '飞书',
    keywords: 'Lark',
  ),
  'bot-dingtalk': _Feature.connection(
    Icons.notifications_none_rounded,
    '配置钉钉机器人和回调地址',
    title: '钉钉',
  ),
};

String _featureLabel(OndraPluginInfo entry) =>
    _features[entry.id]?.title ??
    pluginConfigCatalog[entry.id]?.title ??
    pluginServiceName(entry.id);

String _featureTitle(OndraPluginInfo entry) => _features.containsKey(entry.id)
    ? pluginDisplayName(entry.id, entry.name, label: t(_featureLabel(entry)))
    : pluginDisplayName(entry.id, entry.name);

bool _matches(OndraPluginInfo entry, String query) {
  final feature = _features[entry.id];
  final spec = pluginConfigCatalog[entry.id];
  // 只查公开的名称与字段说明，搜索不读取已保存的值和凭据。
  final terms = [
    entry.id,
    entry.name,
    pluginDisplayName(entry.id, entry.name),
    if (settingsClient.developerMode) ...[entry.layer, ...entry.dependencies],
    if (feature != null) ...[
      _featureLabel(entry),
      feature.group,
      feature.summary,
      feature.keywords,
    ] else
      entry.desc,
    if (spec != null) ...[
      spec.title,
      if (spec.toggle != null) spec.toggle!.label,
      for (final field in spec.fields) ...[
        field.label,
        ...field.options.values,
      ],
    ],
  ];
  return terms.any(
    (term) =>
        term.toLowerCase().contains(query) ||
        t(term).toLowerCase().contains(query),
  );
}

class _DesktopExtensions extends StatelessWidget {
  const _DesktopExtensions({
    required this.plugins,
    required this.tab,
    required this.search,
    required this.query,
    required this.scroll,
    required this.onTab,
    required this.showTechnicalMatches,
    required this.onToggleMatches,
    required this.onQuery,
    required this.row,
  });

  final PluginsClient plugins;
  final _ExtensionTab tab;
  final TextEditingController search;
  final String query;
  final ScrollController scroll;
  final ValueChanged<_ExtensionTab> onTab;
  final bool showTechnicalMatches;
  final VoidCallback onToggleMatches;
  final ValueChanged<String> onQuery;
  final Widget Function(OndraPluginInfo) row;

  void _clear() {
    search.clear();
    onQuery('');
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final searching = query.isNotEmpty;
    final advanced = tab == _ExtensionTab.management;
    final entries = plugins.entries;
    final byId = {for (final entry in entries) entry.id: entry};
    final groups = <String, List<OndraPluginInfo>>{};
    void add(String title, OndraPluginInfo entry) {
      if (searching && !_matches(entry, query)) return;
      (groups[title] ??= []).add(entry);
    }

    // 每个插件只归一个分区。搜索跨分区，但仍以插件本身的归属展示。
    for (final item in _features.entries) {
      final entry = byId[item.key];
      if (entry == null) continue;
      final feature = item.value;
      if (searching || feature.tab == tab) add(feature.group, entry);
    }
    for (final entry in entries) {
      if (_features.containsKey(entry.id)) continue;
      if (_desktopIntegrations.contains(entry.id) && entry.switchable) {
        if (searching || tab == _ExtensionTab.features) add('桌面集成', entry);
      } else if (pluginConfigCatalog.containsKey(entry.id)) {
        if (searching || tab == _ExtensionTab.features) add('其他功能', entry);
      } else if (entry.group == 'custom') {
        if (searching || tab == _ExtensionTab.features) add('自定义插件', entry);
      } else if (searching) {
        add('高级管理', entry);
      } else if (advanced) {
        final group = _PluginsPageState._groups
            .where((g) => g.key == entry.group)
            .firstOrNull;
        add(
          entry.group == 'extensions' ? '后台服务' : group?.label ?? '其他组件',
          entry,
        );
      }
    }

    final count = groups.values.fold(0, (n, group) => n + group.length);
    final items = <Widget>[];
    if (advanced && !searching && count > 0) {
      final managed = groups.values.expand((group) => group);
      final summary = pluginRuntimeSummary([
        for (final e in managed) (enabled: e.enabled, runtime: e.runtime),
      ]);
      items.add(
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 4),
          child: Text(
            t('{total} 项 · {enabled} 项配置启用 · {state}', {
              'total': '$count',
              'enabled': '${managed.where((e) => e.enabled).length}',
              'state': t(summary),
            }),
            style: ondraText(
              OndraType.meta,
              height: 1.5,
              color: s.ink60,
            ),
          ),
        ),
      );
    }
    for (final section in groups.entries) {
      // 普通搜索先给出功能入口，避免把底层服务开关当作用户偏好。
      if (!advanced && section.key == '高级管理') {
        items.add(
          TextButton(
            onPressed: onToggleMatches,
            style: TextButton.styleFrom(
              foregroundColor: s.ink80,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    t('高级管理 · {n} 项', {'n': '${section.value.length}'}),
                    style: ondraText(
                      OndraType.control,
                      weight: OndraWeight.control,
                      color: s.ink80,
                      height: 20 / 14,
                    ),
                  ),
                ),
                Icon(
                  showTechnicalMatches ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                ),
              ],
            ),
          ),
        );
        if (showTechnicalMatches) {
          for (final entry in section.value) {
            items.add(row(entry));
          }
        }
        continue;
      }
      items.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(0, OndraLayout.sectionGap, 0, 8),
          child: Semantics(
            header: true,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    section.key,
                    style: ondraText(
                      OndraType.title,
                      weight: OndraWeight.control,
                      color: s.ink,
                      height: 22 / 16,
                    ),
                  ),
                ),
                Text(
                  '${section.value.length}',
                  style: ondraText(
                    OndraType.meta,
                    color: s.ink40,
                    height: 16 / 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      for (final entry in section.value) {
        items.add(row(entry));
      }
    }
    if (count == 0) {
      items.add(
        !plugins.loaded && entries.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: OndraSkeletonList(
                  rows: 4,
                  rowHeight: 58,
                  label: '正在读取插件…',
                ),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  children: [
                    Text(
                      searching ? '没有匹配的插件' : '暂无可用插件',
                      style: ondraText(
                        OndraType.title,
                        weight: OndraWeight.control,
                        color: s.ink,
                        height: 22 / 16,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (searching)
                      Text(
                        '试试其他关键词',
                        style: ondraText(
                          OndraType.meta,
                          color: s.ink60,
                          height: 18 / 12,
                        ),
                      )
                    else
                      OndraSmallButton(
                        label: '重新加载',
                        filled: false,
                        onTap: plugins.load,
                      ),
                  ],
                ),
              ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) => OndraPage(
        title: '插件扩展',
        scroll: false,
        padding: EdgeInsets.zero,
        actions: [
          SizedBox(
            width: (box.maxWidth * .6).clamp(128, 290),
            child: Stack(
              alignment: Alignment.centerRight,
              children: [
                OndraField(
                  controller: search,
                  hint: '搜索功能、设置或插件',
                  height: 38,
                  fontSize: 13,
                  radius: 9,
                  prefixIcon: Glyph(Glyphs.search, size: 16, color: s.ink45),
                  onChanged: onQuery,
                ),
                if (searching)
                  GlyphButton(
                    glyph: Glyphs.close,
                    tooltip: OndraI18nScope.translate(context, '清除搜索'),
                    size: 30,
                    glyphSize: 16,
                    color: s.ink45,
                    onTap: _clear,
                  ),
              ],
            ),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SizedBox(
                height: 44,
                child: searching
                    ? Row(
                        children: [
                          Expanded(
                            child: Text(
                              t('找到 {n} 项', {'n': '$count'}),
                              style: ondraText(
                                OndraType.control,
                                weight: OndraWeight.control,
                                color: s.ink,
                                height: 20 / 14,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _clear,
                            child: const Text('退出搜索'),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          for (final item in _ExtensionTab.values)
                            _TabButton(
                              tab: item,
                              selected: tab == item,
                              onTap: () => onTab(item),
                            ),
                        ],
                      ),
              ),
            ),
            const OndraHairline(),
            if (plugins.error != null || plugins.notice != null)
              _ExtensionNotice(plugins: plugins),
            Expanded(
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(scrollbars: false),
                child: Scrollbar(
                  interactive: true,
                  controller: scroll,
                  thumbVisibility: true,
                  thickness: 8,
                  radius: const Radius.circular(4),
                  child: ListView.builder(
                    key: PageStorageKey(
                      searching ? 'extension-search' : 'extension-${tab.name}',
                    ),
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    itemCount: items.length,
                    itemBuilder: (_, i) => items[i],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.tab,
    required this.selected,
    required this.onTap,
  });
  final _ExtensionTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Flexible(
      child: Padding(
        padding: const EdgeInsets.only(right: 14),
        child: Semantics(
          selected: selected,
          button: true,
          child: InkWell(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    width: 2,
                    color: selected ? s.ink : Colors.transparent,
                  ),
                ),
              ),
              child: Center(
                widthFactor: 1,
                child: Text(
                  tab.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ondraText(
                    14,
                    weight: selected ? 600 : 400,
                    color: selected ? s.ink : s.ink60,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DesktopExtensionRow extends StatelessWidget {
  const _DesktopExtensionRow({
    super.key,
    required this.entry,
    required this.configure,
    required this.control,
  });
  final OndraPluginInfo entry;
  final VoidCallback? configure;
  final Widget? control;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final e = entry;
    final feature = _features[e.id];
    final technical =
        feature == null &&
        control == null &&
        !pluginConfigCatalog.containsKey(e.id);
    final title = _featureTitle(e);
    final description = feature?.summary ?? e.desc;
    final detail = technical
        ? [
            if (e.version != '-') 'v${e.version}',
            t(e.runtimeDescription),
            if (!e.switchable) t(e.profileBacked ? '受保护' : '随包声明'),
          ].join('  ·  ')
        : null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _showExtensionDetails(context, entry, configure),
        hoverColor: s.fillHover,
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Row(
            children: [
              if (!technical) ...[
                Container(
                  height: 32,
                  width: 32,
                  decoration: BoxDecoration(
                    color: s.fillFaint,
                    borderRadius: BorderRadius.circular(OndraRadius.md),
                  ),
                  child: Icon(
                    feature?.icon ?? Icons.extension_outlined,
                    size: 18,
                    color: s.ink60,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: s.lineFaint)),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: ondraText(
                                technical ? OndraType.body : OndraType.control,
                                weight: OndraWeight.control,
                                height: 20 / 14,
                                color: s.ink,
                              ),
                            ),
                            if (description.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: ondraText(
                                  OndraType.meta,
                                  height: 18 / 12,
                                  color: s.ink60,
                                ),
                              ),
                            ],
                            if (settingsClient.developerMode)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: _PluginTrace(e, technical: technical),
                              )
                            else if (detail != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                detail,
                                style: ondraText(
                                  OndraType.caption,
                                  height: 16 / 11,
                                  color: s.ink45,
                                ),
                              ),
                            ] else if (!e.profileBacked) ...[
                              Text(
                                '随包声明',
                                style: ondraText(
                                  OndraType.caption,
                                  color: s.ink45,
                                  height: 16 / 11,
                                ),
                              ),
                            ] else if (!e.enabled ||
                                e.runtime == PluginRuntimeState.policyBlocked ||
                                e.runtime == PluginRuntimeState.stopped) ...[
                              const SizedBox(height: 3),
                              Text(
                                !e.enabled
                                    ? (e.runtime == PluginRuntimeState.running
                                          ? '重启后关闭'
                                          : '已关闭')
                                    : e.runtimeDescription,
                                style: ondraText(
                                  OndraType.caption,
                                  height: 16 / 11,
                                  color: s.ink45,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (configure != null) ...[
                        const SizedBox(width: 8),
                        Semantics(
                          label: t('配置{name}', {'name': title}),
                          child: OndraLinkButton(
                            label: '配置',
                            color: s.ink60,
                            onTap: configure,
                          ),
                        ),
                      ],
                      if (control != null) ...[
                        const SizedBox(width: 12),
                        Semantics(label: title, child: control),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showExtensionDetails(
  BuildContext context,
  OndraPluginInfo entry,
  VoidCallback? configure,
) async {
  final s = OndraSkin.of(context);
  Widget line(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 9),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: ondraText(OndraType.meta, color: s.ink60, height: 1.5),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: ondraText(OndraType.meta, color: s.ink, height: 1.5),
          ),
        ),
      ],
    ),
  );
  final selected = await OndraDialog.show<bool>(
    context,
    OndraDialog(
      title: _featureTitle(entry),
      width: 480,
      content: SelectionArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              entry.fullDescription.isEmpty
                  ? '此插件没有提供说明。'
                  : entry.fullDescription,
              style: ondraText(
                OndraType.body,
                color: s.ink60,
                height: 20 / 13,
              ),
            ),
            const SizedBox(height: 14),
            const OndraHairline(),
            line('插件标识', entry.id),
            if (entry.version != '-') line('版本', entry.version),
            line('插件运行', entry.runtimeDescription),
            line(
              '插件装载',
              !entry.profileBacked
                  ? '随包声明'
                  : entry.enabled
                  ? '已启用'
                  : '已关闭',
            ),
            if (entry.blockedReason != null) line('管理限制', entry.blockedReason!),
            if (entry.dependencies.isNotEmpty)
              line(
                '依赖服务',
                entry.dependencies
                    .map((id) {
                      final name = pluginServiceName(id);
                      return name == id ? id : '${t(name)}  ·  $id';
                    })
                    .join('\n'),
              ),
            if (settingsClient.developerMode) PluginInspection(plugin: entry),
          ],
        ),
      ),
      actions: [
        const OndraDialogButton(label: '关闭'),
        if (configure != null)
          const OndraDialogButton(label: '配置', value: true, filled: true),
      ],
    ),
  );
  if (selected == true && context.mounted) configure?.call();
}

class _FeatureSwitch extends StatefulWidget {
  const _FeatureSwitch({required this.id, required this.field});
  final String id;
  final PluginField field;

  @override
  State<_FeatureSwitch> createState() => _FeatureSwitchState();
}

class _FeatureSwitchState extends State<_FeatureSwitch> {
  // 这些开关同时出现在偏好设置中，须走原保存路径，避免下次启动时被旧偏好覆盖。
  String? get _setting => switch (widget.id) {
    'ondra-emotion' => 'emotion.enable',
    'ondra-tts' => 'voice.tts',
    'ondra-vision' => 'privacy.screenRead',
    _ => null,
  };

  bool _saving = false;
  late bool _value = _read();

  // 初见和口语润饰还有一个独立的对话开关，不能把服务已加载当成已开启。
  bool get _masterOff =>
      widget.field.key != 'enable' &&
      readPluginOption(widget.id, const PluginField.flag('enable', '', true)) ==
          'false';

  bool _read() =>
      readPluginOption(widget.id, widget.field) == 'true' && !_masterOff;

  Future<void> _change(bool value) async {
    if (_saving) return;
    setState(() => _saving = true);
    final setting = _setting;
    final ok = setting != null
        ? await settingsClient.set(setting, value)
        : savePluginOptions(widget.id, {
            if (value && _masterOff) 'enable': true,
            widget.field.key: value,
          }).ok;
    if (!mounted) return;
    setState(() {
      _saving = false;
      _value = _read();
    });
    final saved = ok && _value == value;
    OndraToast.show(
      context,
      saved ? '已保存。重启空谷后生效。' : '开关未保存，请检查插件配置和文件写入权限。',
      ok: saved,
    );
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '${t(widget.field.label)} · ${t('修改后重启空谷生效')}',
    child: Semantics(
      toggled: _value,
      child: OndraSwitch(value: _value, onChanged: _saving ? null : _change),
    ),
  );
}

class _ExtensionNotice extends StatelessWidget {
  const _ExtensionNotice({required this.plugins});
  final PluginsClient plugins;

  String _message(String error) {
    String name(String id) {
      final match = plugins.entries.where((e) => e.id == id).firstOrNull;
      return match != null && _features.containsKey(id)
          ? t(_featureLabel(match))
          : t(pluginServiceName(id));
    }

    final failure = plugins.writeFailure;
    if (failure != null && failure.blockers.isNotEmpty) {
      return t(
        failure.enabling
            ? '要启用「{name}」，请先开启「{other}」。'
            : '无法关闭「{name}」，「{other}」还在使用它。',
        {
          'name': name(failure.pluginId!),
          'other': failure.blockers.map(name).join('、'),
        },
      );
    }
    if (error.contains('读取失败')) return t('部分插件无法读取，请重新加载。');
    if (error.contains('已被其他操作修改')) return t('配置已在别处更改，请重新加载后再试。');
    return t('更改未保存，请查看详情后重试。');
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final error = plugins.error;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 9, 12, 9),
      color: s.fill,
      child: Row(
        children: [
          Glyph(
            error == null ? Glyphs.check : Glyphs.info,
            size: 16,
            color: s.ink80,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              error == null ? '已保存，重启空谷后生效。当前对话不受影响。' : _message(error),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: ondraText(
                OndraType.meta,
                color: s.ink80,
                height: 18 / 12,
              ),
            ),
          ),
          if (error == null)
            GlyphButton(
              glyph: Glyphs.close,
              tooltip: t('关闭'),
              size: 28,
              glyphSize: 16,
              color: s.ink60,
              onTap: plugins.dismissNotice,
            )
          else
            OndraLinkButton(
              label: '详情',
              onTap: () => OndraDialog.show<void>(
                context,
                OndraDialog(
                  title: '错误详情',
                  content: SelectableText(
                    error,
                    style: ondraText(
                      OndraType.body,
                      color: s.ink80,
                      height: 20 / 13,
                    ),
                  ),
                  actions: const [OndraDialogButton(label: '关闭')],
                ),
              ),
            ),
          if (error != null &&
              (error.contains('读取失败') || error.contains('已被其他操作修改')))
            OndraSmallButton(
              label: '重新加载',
              height: 28,
              fontSize: 12,
              filled: true,
              onTap: plugins.load,
            ),
        ],
      ),
    );
  }
}
