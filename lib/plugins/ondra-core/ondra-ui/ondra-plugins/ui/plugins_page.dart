import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:ondra/plugins/ondra-extensions/ondra-daily-life/ui/daily_life_pane.dart';

import '../../../../../app/i18n.dart';
import '../../../../../app/platform_capabilities.dart';
import '../../../../../design/text_i18n.dart';

import '../../ondra-settings/ui/settings_client.dart';
import '../../ondra-developer/ui/inspection_views.dart';
import '../../contracts/plugin_config_catalog.dart';
import './plugin_config_dialog.dart';
import './plugin_display_names.dart';
import './plugin_options.dart';
import './plugins_client.dart';
import './profile_plugins.dart';
import '../../../../../design/dialog.dart';
import '../../../../../design/glyph.dart';
import '../../../../../design/form_factor.dart';
import '../../../../../design/motion.dart';
import '../../../../../design/page_frame.dart';
import '../../../../../design/primitives.dart';
import '../../../../../design/reveal.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/tokens.dart';

part 'desktop_extensions.dart';

/// 手机沿用原有目录视图。桌面按用户用途展示，共用配置、依赖保护和启停逻辑。
class PluginsPage extends StatefulWidget {
  const PluginsPage({super.key, this.client});

  final PluginsClient? client;

  @override
  State<PluginsPage> createState() => _PluginsPageState();
}

class _PluginsPageState extends State<PluginsPage> {
  static const _dailyLifeId = 'ondra-daily-life';
  String _query = '';
  _ExtensionTab _tab = kIsWeb
      ? _ExtensionTab.management
      : _ExtensionTab.features;
  bool _showTechnicalMatches = false;
  bool _dailyLifeOpen = false;
  String? _setupPersona;
  final _search = TextEditingController();
  final _listScroll = ScrollController();
  final _extensionsGroup = GlobalKey();

  @override
  void dispose() {
    _search.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  void _showExtensions() {
    final header = _extensionsGroup.currentContext;
    if (header != null) {
      Scrollable.ensureVisible(
        header,
        duration: OndraMotion.durationOf(context, OndraMotion.hover),
      );
    }
  }

  void _closeDailyLife() {
    setState(() => _dailyLifeOpen = false);
    if (!ondraIsMobile) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showExtensions();
    });
  }

  Future<void> _edit(OndraPluginInfo entry, PluginConfigSpec spec) async {
    final changed = await OndraDialog.show<bool>(
      context,
      PluginConfigDialog(
        id: entry.id,
        spec: spec,
        title: ondraIsMobile ? null : _featureTitle(entry),
      ),
    );
    if (changed == true && mounted) {
      OndraToast.show(context, '已保存。重启空谷后生效。', ok: true);
    }
  }

  @override
  void initState() {
    super.initState();
    final plugins = widget.client ?? pluginsClient;
    if (plugins.readRuntime != null) unawaited(plugins.load());
  }

  static const List<_Group> _groups = [
    _Group('framework', '应用核心', 'cordis/'),
    _Group('core', '核心插件', 'ondra-core/'),
    _Group('kernel', '对话内核', 'dsh-base/'),
    _Group('extensions', '扩展插件', 'ondra-extensions/'),
    _Group('custom', '自定义插件', 'ondra-custom/'),
  ];

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);

    final plugins = widget.client ?? pluginsClient;
    return AnimatedBuilder(
      animation: Listenable.merge([plugins, settingsClient]),
      builder: (context, _) {
        if (_dailyLifeOpen) {
          return OndraPage(
            key: const ValueKey('daily-life-detail'),
            title: pluginDisplayName(
              _dailyLifeId,
              '每日生活',
              label: ondraIsMobile ? null : t('每日生活'),
            ),
            scroll: false,
            actions: [
              OndraSmallButton(
                label: '返回插件扩展',
                filled: false,
                onTap: _closeDailyLife,
              ),
            ],
            child: Material(
              type: MaterialType.transparency,
              child: DailyLifePane(
                desktopSettings: !ondraIsMobile,
                setupPersona: _setupPersona,
              ),
            ),
          );
        }
        if (!ondraIsMobile) {
          return _DesktopExtensions(
            plugins: plugins,
            tab: _tab,
            search: _search,
            query: _query,
            scroll: _listScroll,
            onTab: (value) => setState(() => _tab = value),
            showTechnicalMatches: _showTechnicalMatches,
            onToggleMatches: () =>
                setState(() => _showTechnicalMatches = !_showTechnicalMatches),
            onQuery: (value) {
              if (_query.isNotEmpty &&
                  value.trim().isNotEmpty &&
                  _listScroll.hasClients) {
                _listScroll.jumpTo(0);
              }
              setState(() {
                _query = value.trim().toLowerCase();
                _showTechnicalMatches = false;
              });
            },
            row: (entry) => _row(entry, plugins),
          );
        }
        final entries = plugins.entries.where((entry) {
          if (_query.isEmpty) return true;
          final title = pluginConfigCatalog[entry.id]?.title ?? '';
          final name = pluginDisplayName(entry.id, entry.name);
          final technical = settingsClient.developerMode
              ? ' ${entry.layer} ${entry.dependencies.join(' ')}'
              : '';
          return '$name ${entry.name} ${entry.id} $title$technical'
              .toLowerCase()
              .contains(_query);
        }).toList();

        return OndraPage(
          key: const ValueKey('plugins-list'),
          title: '插件扩展',
          scroll: false,
          padding: EdgeInsets.zero,
          actions: [
            if (entries.any((entry) => entry.group == 'extensions'))
              OndraSmallButton(
                label: '跳到扩展插件',
                filled: false,
                onTap: _showExtensions,
              ),
          ],
          subtitle: _query.isNotEmpty
              ? '${entries.length} 项匹配'
              : entries.isEmpty
              ? '清单未加载'
              // W25：「配置启用」与「实际启动」必须分开说。合成一句会让
              // 「108 项已启用、实际却关着持续命令行」看起来完全正常。
              : '${entries.length} 项 · ${plugins.enabledCount} 项配置启用 · '
                    '${pluginRuntimeSummary([for (final e in entries) (enabled: e.enabled, runtime: e.runtime)])}',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (plugins.entries.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: OndraField(
                    controller: _search,
                    hint: '搜索插件',
                    height: 48,
                    fontSize: 16,
                    prefixIcon: Glyph(Glyphs.search, size: 16, color: s.ink40),
                    onChanged: (text) {
                      if (_listScroll.hasClients) _listScroll.jumpTo(0);
                      setState(() => _query = text.trim().toLowerCase());
                    },
                  ),
                ),
              Expanded(
                child: OndraScroll(
                  controller: _listScroll,
                  thumbVisibility: true,
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: _pluginList(s, entries, plugins),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _pluginList(
    OndraSkin s,
    List<OndraPluginInfo> entries,
    PluginsClient plugins,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (plugins.error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
          child: Text(
            plugins.error!,
            style: ondraText(
              OndraType.meta,
              color: s.ink60,
              height: 18 / 12,
            ),
          ),
        ),
      if (plugins.notice != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
          child: Text(
            plugins.notice!,
            style: ondraText(
              OndraType.meta,
              color: s.ink60,
              height: 18 / 12,
            ),
          ),
        ),
      for (var g = 0; g < _groups.length; g++)
        if (_query.isEmpty ||
            entries.any((entry) => entry.group == _groups[g].key)) ...[
          if (g > 0) const SizedBox(height: OndraLayout.sectionGap),
          _GroupHeader(
            key: _groups[g].key == 'extensions' ? _extensionsGroup : null,
            group: _groups[g],
            count: entries.where((e) => e.group == _groups[g].key).length,
          ),
          ..._rowsOf(s, entries, _groups[g].key, plugins),
        ],
      const SizedBox(height: OndraLayout.sectionGap),
      Text(
        '开关只写入本机 profile，下次重启内核后生效；受保护项与仍被依赖的插件不能关闭。',
        style: ondraText(
          OndraType.meta,
          color: s.ink45,
          height: 18 / 12,
        ),
      ),
    ],
  );

  List<Widget> _rowsOf(
    OndraSkin s,
    List<OndraPluginInfo> entries,
    String key,
    PluginsClient plugins,
  ) {
    final items = entries.where((e) => e.group == key).toList();
    if (items.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
          child: Text(
            '暂无插件',
            style: ondraText(
              OndraType.meta,
              color: s.ink45,
              height: 18 / 12,
            ),
          ),
        ),
      ];
    }
    return [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) _InsetHairline(color: s.lineFaint),
        OndraReveal(index: i, child: _row(items[i], plugins)),
      ],
    ];
  }

  Widget _row(OndraPluginInfo entry, PluginsClient plugins) {
    final spec = pluginConfigCatalog[entry.id];
    final local = entry.profileBacked && ondraCapabilities.localModel;
    final available =
        local &&
        entry.enabled &&
        entry.runtime != PluginRuntimeState.policyBlocked;
    final daily = entry.id == _dailyLifeId;
    void openWeek([String? setupPersona]) => setState(() {
      _dailyLifeOpen = true;
      _setupPersona = setupPersona;
    });
    final ValueChanged<bool>? toggle = plugins.saving
        ? null
        : (value) => plugins.toggle(entry.id, value);
    if (ondraIsMobile) {
      return _MobilePluginRow(
        key: ValueKey(entry.id),
        entry: entry,
        onChanged: toggle,
        onConfigure: local && entry.enabled && daily
            ? openWeek
            : local && spec != null
            ? () => _edit(entry, spec)
            : null,
      );
    }

    // 插件装配与用户偏好是两层设置。仅独立接入项和自定义插件提供装配开关。
    final managedByUser =
        _features[entry.id]?.tab == _ExtensionTab.connections ||
        entry.group == 'custom' ||
        _desktopIntegrations.contains(entry.id);
    final canRestore =
        local &&
        !entry.enabled &&
        !managedByUser &&
        (spec != null || daily) &&
        entry.switchable &&
        entry.runtime != PluginRuntimeState.policyBlocked;

    VoidCallback? configure;
    if (available && daily) {
      configure = openWeek;
    } else if (available && entry.id == 'ondra-diary') {
      configure = () => showCurrentLifeDiary(context);
    } else if ((available || (local && managedByUser)) &&
        spec != null &&
        spec.fields.isNotEmpty) {
      configure = () => _edit(entry, spec);
    }

    Widget? control;
    if (available && daily) {
      control = DailyLifeSwitch(onSetup: openWeek);
    } else if (available && spec?.toggle != null) {
      control = _FeatureSwitch(id: entry.id, field: spec!.toggle!);
    } else if ((managedByUser && entry.switchable) || canRestore) {
      control = Tooltip(
        message: t(canRestore ? '先启用插件，重启空谷后可用' : '修改后重启空谷生效'),
        child: OndraSwitch(value: entry.enabled, onChanged: toggle),
      );
    }
    return _DesktopExtensionRow(
      key: ValueKey(entry.id),
      entry: entry,
      configure: configure,
      control: control,
    );
  }
}

/// 一个分类：标签 + 目录名 + 条数。目录名用等宽感的灰字，和标签的层级分开。
class _Group {
  const _Group(this.key, this.label, this.path);

  final String key;
  final String label;
  final String path;
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({super.key, required this.group, required this.count});

  final _Group group;
  final int count;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                group.label,
                style: ondraText(
                  OndraType.title,
                  weight: OndraWeight.control,
                  color: s.ink,
                  height: 22 / 16,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$count 项',
            style: ondraText(
              OndraType.meta,
              color: s.ink40,
              height: 16 / 12,
            ),
          ),
        ],
      ),
    );
  }
}

/// 手机列表行内分隔线。
class _InsetHairline extends StatelessWidget {
  const _InsetHairline({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: OndraHairline(color: color),
    );
  }
}

/// Product names stay the same. Only the additional service information
/// depends on the user's display preference.
class _PluginTrace extends StatelessWidget {
  const _PluginTrace(this.entry, {this.technical = false});
  final OndraPluginInfo entry;
  final bool technical;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final detail = [
      if (technical && e.version != '-') 'v${e.version}',
      if (!e.profileBacked)
        '随包声明'
      else ...[
        e.enabled ? '配置开启' : '配置关闭',
        if (!e.switchable) '受保护',
      ],
      e.runtimeDescription,
      if (e.dependencies.isNotEmpty) '依赖 ${e.dependencies.length} 项',
    ];
    return Text(
      detail.join(' · '),
      style: ondraText(
        OndraType.meta,
        height: 1.4,
        color: OndraSkin.of(context).ink60,
      ),
    );
  }
}

class _MobilePluginRow extends StatelessWidget {
  const _MobilePluginRow({
    super.key,
    required this.entry,
    required this.onChanged,
    this.onConfigure,
  });

  final OndraPluginInfo entry;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onConfigure;

  void _showDescription(BuildContext context) {
    final skin = OndraSkin.of(context);
    final description = Text(
      entry.fullDescription.isEmpty ? '此插件没有提供说明。' : entry.fullDescription,
      style: ondraText(OndraType.body, color: skin.ink60, height: 20 / 13),
    );
    unawaited(
      OndraDialog.show<void>(
        context,
        OndraDialog(
          title: pluginDisplayName(entry.id, entry.name),
          width: 480,
          content: SelectionArea(
            child: settingsClient.developerMode
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      description,
                      PluginInspection(plugin: entry),
                    ],
                  )
                : description,
          ),
          actions: const [OndraDialogButton(label: '关闭')],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final e = entry;
    final name = pluginDisplayName(e.id, e.name);
    // 手机列表与桌面共用同一份「用途说明」：随包清单/catalog 里按用途写好的短句
    // 已经做了国际化，直接贴插件元数据原文会长一截，英文界面下还常常整句是中文。
    // 完整说明仍在详情对话框里（`fullDescription`），这里只收短句。
    final description = _features[e.id]?.summary ?? e.desc;

    final state = switch (e.runtime) {
      PluginRuntimeState.running => '内核已启动',
      PluginRuntimeState.stopped => '内核未启动',
      PluginRuntimeState.policyBlocked => '平台策略已关闭',
      PluginRuntimeState.unknown =>
        e.profileBacked ? (e.enabled ? '已启用' : '已禁用') : '随包声明',
    };
    return OndraPressable(
      onTap: () => _showDescription(context),
      scale: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    style: ondraText(
                      OndraType.title,
                      weight: OndraWeight.control,
                      color: s.ink,
                      height: 22 / 16,
                    ),
                  ),
                ),
                if (e.switchable)
                  Semantics(
                    label: name,
                    child: OndraSwitch(value: e.enabled, onChanged: onChanged),
                  ),
              ],
            ),
            if (description.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ondraText(
                  OndraType.body,
                  color: s.ink60,
                  height: 19 / 13,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                if (settingsClient.developerMode)
                  _PluginTrace(e)
                else
                  Text(
                    state,
                    style: ondraText(
                      OndraType.meta,
                      color: s.ink60,
                      height: 16 / 12,
                    ),
                  ),
                if (e.version != '-')
                  Text(
                    'v${e.version}',
                    style: ondraText(
                      OndraType.meta,
                      color: s.ink60,
                      height: 16 / 12,
                    ),
                  ),
                if (e.blockedReason != null)
                  Text(
                    e.blockedReason!,
                    style: ondraText(
                      OndraType.meta,
                      color: s.ink60,
                      height: 16 / 12,
                    ),
                  ),
              ],
            ),
            if (onConfigure != null) ...[
              const SizedBox(height: 4),
              OndraLinkButton(label: '配置', onTap: onConfigure),
            ],
          ],
        ),
      ),
    );
  }
}
