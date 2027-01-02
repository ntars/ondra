import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../app/i18n.dart';
import '../../../../../app/platform_capabilities.dart';
import '../../../../../app/version.dart';
import '../../../../../design/glyph.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../ondra-chat/ui/android_persona_switch.dart';
import '../../ui/mobile_page_layer.dart';
import '../../ui/module.dart';
import '../../ui/registry.dart';
import '../../ui/shell_state.dart';
import '../ondra-persona/ui/mobile_persona_avatar.dart';
import '../ondra-persona/ui/persona_client.dart';
import 'android_settings_widgets.dart';
import 'settings_sections.dart';
import '../../contracts/settings_spec.dart';

class AndroidSettingsHome extends StatefulWidget {
  const AndroidSettingsHome({super.key, this.searching = false});
  final bool searching;

  @override
  State<AndroidSettingsHome> createState() => _AndroidSettingsHomeState();
}

class _AndroidSettingsHomeState extends State<AndroidSettingsHome> {
  final _query = TextEditingController();

  @override
  void didUpdateWidget(AndroidSettingsHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.searching && oldWidget.searching) _query.clear();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shell = ShellScope.of(context);
    final skin = OndraSkin.of(context);
    final results = ListenableBuilder(
      listenable: Listenable.merge([
        personaClient,
        androidPersonaSwitch,
        OndraI18n.instance,
        _query,
      ]),
      builder: (context, _) => AndroidSettingsDirectory(
        key: PageStorageKey(
          widget.searching ? 'settings-search' : 'android-settings-home',
        ),
        query: _query.text,
      ),
    );
    if (!widget.searching) {
      return MobilePageLayer(
        title: '设置',
        headerAction: GlyphButton(
          tooltip: OndraI18nScope.translate(context, '搜索设置'),
          glyph: Glyphs.search,
          hitSize: 48,
          glyphSize: 22,
          color: skin.ink,
          onTap: () => shell.searchingSettings = true,
        ),
        child: results,
      );
    }
    return ColoredBox(
      color: skin.surface,
      child: Column(
        children: [
          SizedBox(
            height: 52,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 4, 2),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      autofocus: true,
                      controller: _query,
                      textInputAction: TextInputAction.search,
                      style: ondraText(16, color: skin.ink),
                      cursorColor: skin.ink,
                      decoration: InputDecoration(
                        hintText: OndraI18nScope.translate(context, '搜索设置'),
                        hintStyle: ondraText(
                          OndraType.title,
                          color: skin.ink60,
                        ),
                        filled: true,
                        fillColor: skin.fill,
                        border: OutlineInputBorder(
                          borderSide: BorderSide.none,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 10,
                        ),
                        prefixIcon: Glyph(
                          Glyphs.search,
                          size: 20,
                          color: skin.ink60,
                        ),
                        suffixIcon: ValueListenableBuilder(
                          valueListenable: _query,
                          builder: (context, value, _) => value.text.isEmpty
                              ? const SizedBox.shrink()
                              : GlyphButton(
                                  glyph: Glyphs.close,
                                  tooltip: OndraI18nScope.translate(
                                    context,
                                    '清除搜索',
                                  ),
                                  size: 28,
                                  hitSize: 44,
                                  glyphSize: 18,
                                  color: skin.ink45,
                                  onTap: _query.clear,
                                ),
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      shell.searchingSettings = false;
                    },
                    child: Text(
                      '取消',
                      style: ondraText(
                        OndraType.title,
                        color: skin.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: results),
        ],
      ),
    );
  }
}

/// 首页、分组和搜索共用入口。搜索直接进入原有详情，返回时保留搜索词。
class AndroidSettingsDirectory extends StatelessWidget {
  const AndroidSettingsDirectory({super.key, this.section, this.query = ''});

  final AndroidSettingsSection? section;
  final String query;

  @override
  Widget build(BuildContext context) {
    final shell = ShellScope.of(context);
    final skin = OndraSkin.of(context);
    final term = query.trim().toLowerCase();
    final searching = term.isNotEmpty;
    final home = section == null && !searching;

    bool matches(String label) =>
        label.toLowerCase().contains(term) ||
        t(label).toLowerCase().contains(term);

    void open(ShellPane pane) {
      FocusManager.instance.primaryFocus?.unfocus();
      shell.settingsPane = pane;
      shell.settingsOpen = true;
    }

    Widget icon(IconData glyph) => Icon(glyph, size: 22, color: skin.ink60);

    // 只查可见的设置名和选项。不读取用户配置、密钥或聊天内容。
    AndroidSettingTile? link(
      ShellPane pane,
      IconData glyph, {
      String? value,
      List<String> extra = const [],
    }) {
      String? matched;
      if (searching && !matches(pane.androidTitle)) {
        matched = extra.where(matches).firstOrNull;
        for (final key in pane.settingKeys) {
          if (matched != null) break;
          final spec = ondraSettingSpec(key);
          final label = spec.textFor(mobile: true).label;
          if (matches(label) || spec.options.any((o) => matches(o.label))) {
            matched = label;
          }
        }
        if (matched == null) return null;
      }
      return AndroidSettingTile(
        leading: icon(glyph),
        title: pane.androidTitle,
        description: matched,
        value: value,
        chevron: true,
        onTap: () => open(pane),
      );
    }

    AndroidSettingTile? moduleLink(OndraModule module) {
      if (!matches(module.label)) return null;
      return AndroidSettingTile(
        leading: Glyph(module.glyph, size: 22, color: skin.ink60),
        title: module.label,
        chevron: true,
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          shell.openMobilePage(module.id);
        },
      );
    }

    AndroidSettingTile directory(AndroidSettingsSection target) {
      final glyph = switch (target) {
        AndroidSettingsSection.data => Icons.folder_outlined,
        AndroidSettingsSection.help => Icons.help_outline_rounded,
      };
      return AndroidSettingTile(
        leading: icon(glyph),
        title: target.title,
        chevron: true,
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          shell.settingsSection = target;
        },
      );
    }

    final children = <Widget>[];
    void group(List<Widget?> links, {String? title}) {
      final rows = links.nonNulls.toList();
      if (rows.isEmpty) return;
      if (children.isNotEmpty && title == null) {
        children.add(const SizedBox(height: 12));
      }
      children.add(
        AndroidSettingsGroup(title: title, dividerInset: 52, children: rows),
      );
    }

    // “备份”命中具体页面时，只给直达结果；只命中分组名时仍可以进入分组。
    void sectionLinks(AndroidSettingsSection target, List<Widget?> links) {
      if (searching && links.nonNulls.isEmpty && matches(target.title)) {
        group([directory(target)]);
      } else {
        group(links, title: searching ? target.title : null);
      }
    }

    if (section == null) {
      final persona = androidPersonaSwitch.target ?? personaClient.active;
      if ([
        persona.name,
        ShellPane.persona.androidTitle,
        '角色',
        '更换头像',
        '关系身份',
        '我的界面昵称',
        '导入人设包',
        'Skill',
      ].any(matches)) {
        children.add(
          ColoredBox(
            color: skin.surface,
            child: AndroidSettingTile(
              leading: MobilePersonaAvatar(persona: persona, size: 48),
              title: persona.name,
              prominent: true,
              description: ShellPane.persona.androidTitle,
              value: androidPersonaSwitch.pending
                  ? '正在重连…'
                  : (personaClient.pendingPackChange ? '待重连' : null),
              chevron: true,
              onTap: () => open(ShellPane.persona),
            ),
          ),
        );
      }
      group([
        link(ShellPane.conversation, Icons.chat_bubble_outline_rounded),
        if (ondraCapabilities.modelApi)
          link(
            ShellPane.modelApi,
            Icons.hub_outlined,
            extra: const ['自定义 API', 'API Key', 'Magpie 网关'],
          ),
        link(ShellPane.memory, Icons.auto_stories_outlined),
        link(ShellPane.voice, Icons.graphic_eq_rounded),
      ]);
      group([
        link(
          ShellPane.general,
          Icons.palette_outlined,
          extra: ['主题', for (final mode in ThemeMode.values) mode.settingLabel],
        ),
        link(ShellPane.notifications, Icons.notifications_none_rounded),
        link(
          ShellPane.privacy,
          Icons.lock_outline_rounded,
          extra: const ['系统权限', '网页白名单', 'API Key 存放'],
        ),
      ]);
    }

    const data = AndroidSettingsSection.data;
    const help = AndroidSettingsSection.help;
    if (home) {
      group(AndroidSettingsSection.values.map(directory).toList());
    }
    if (section == data || searching) {
      sectionLinks(data, [
        link(
          ShellPane.storage,
          Icons.storage_outlined,
          extra: const ['清除缓存', '导出全部数据', '清空全部数据'],
        ),
        for (final id in ['backup', 'transfer'])
          if (OndraRegistry.byId(id) case final module?) moduleLink(module),
      ]);
    }
    if (section == help || searching) {
      sectionLinks(help, [
        if (OndraRegistry.byId('guide') case final guide?) moduleLink(guide),
        link(
          ShellPane.feedback,
          Icons.feedback_outlined,
          extra: const ['建议详情'],
        ),
        link(
          ShellPane.about,
          Icons.info_outline,
          value: 'v$ondraVersion',
          extra: const ['开源许可', '检查更新'],
        ),
      ]);
      group([
        for (final log in OndraRegistry.byGroup(OndraGroup.logs))
          moduleLink(log),
      ], title: '日志');
    }

    return AndroidSettingsList(
      home: home,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...children,
          if (children.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 18),
              child: Column(
                children: [
                  Text(
                    '没有匹配的设置',
                    style: ondraText(
                      OndraType.title,
                      weight: OndraWeight.control,
                      color: skin.ink,
                      height: 22 / 16,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '试试其他关键词',
                    style: ondraText(
                      OndraType.meta,
                      color: skin.ink60,
                      height: 18 / 12,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
