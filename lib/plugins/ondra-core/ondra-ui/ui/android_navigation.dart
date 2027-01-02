import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../app/i18n.dart';
import '../../../../design/primitives.dart';
import '../../../../design/skin.dart';
import '../../../../design/text_i18n.dart';
import '../../../../design/tokens.dart';
import '../ondra-backup/ui/timeline/timeline_stage.dart';
import '../ondra-browser/ui/browser_client.dart';
import '../ondra-browser/ui/browser_page.dart';
import '../ondra-chat/ui/ambient_rail.dart' show MobileChatStatus;
import '../ondra-settings/ui/android_settings_home.dart';
import '../ondra-settings/ui/console_sheet.dart';
import 'mobile_page_layer.dart';
import 'registry.dart';
import 'shell_state.dart';

export '../ondra-settings/ui/android_settings_home.dart'
    show AndroidSettingsHome;

class AndroidNavigation extends StatelessWidget {
  const AndroidNavigation({super.key});
  static const _barHeight = 62.0;
  static const height = _barHeight + 1; // 含上沿分隔线。

  @override
  Widget build(BuildContext context) {
    final shell = ShellScope.of(context);
    final s = OndraSkin.of(context);
    final tabs = [
      for (final tab in AndroidTab.values)
        if (tab != AndroidTab.plugins || OndraRegistry.byId('plugins') != null)
          tab,
    ];
    Widget icon(AndroidTab tab, {bool selected = false}) {
      final glyph = switch (tab) {
        AndroidTab.chat =>
          selected
              ? Icons.chat_bubble_rounded
              : Icons.chat_bubble_outline_rounded,
        AndroidTab.status =>
          selected ? Icons.monitor_heart_rounded : Icons.monitor_heart_outlined,
        AndroidTab.plugins =>
          selected ? Icons.extension_rounded : Icons.extension_outlined,
        AndroidTab.settings =>
          selected ? Icons.settings_rounded : Icons.settings_outlined,
      };
      return Icon(glyph, size: 23, color: selected ? s.ink : s.ink60);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const OndraHairline(),
        NavigationBar(
          height: _barHeight,
          elevation: 0,
          backgroundColor: s.surface,
          surfaceTintColor: Colors.transparent,
          indicatorColor: Colors.transparent,
          labelPadding: const EdgeInsets.only(top: 3),
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            final current = states.contains(WidgetState.selected);
            return ondraText(
              12,
              weight: current ? OndraWeight.control : OndraWeight.subtle,
              color: current ? s.ink : s.ink60,
            );
          }),
          selectedIndex: tabs.indexOf(shell.androidTab),
          onDestinationSelected: (index) {
            FocusManager.instance.primaryFocus?.unfocus();
            final tab = tabs[index];
            if (tab == AndroidTab.settings &&
                tab == shell.androidTab &&
                browserClient.visible) {
              browserClient.close();
            }
            shell.selectAndroidTab(tab);
          },
          destinations: [
            for (final tab in tabs)
              NavigationDestination(
                icon: icon(tab),
                selectedIcon: icon(tab, selected: true),
                label: OndraI18nScope.translate(context, tab.label),
              ),
          ],
        ),
      ],
    );
  }
}

class AndroidStatusPage extends StatelessWidget {
  const AndroidStatusPage({super.key, required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) {
    final shell = ShellScope.of(context);
    final memory = OndraRegistry.byId('memory');
    return MobileChatStatus(
      active: active,
      headerAction: memory == null
          ? null
          : TextButton(
              onPressed: () => shell.openMobilePage(memory.id),
              style: TextButton.styleFrom(
                foregroundColor: OndraSkin.of(context).ink,
                // 表头右侧的常驻入口：命中区不小于 48，缩进与标题同一条基线。
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: ondraText(14, weight: OndraWeight.title, height: 1.4),
              ),
              child: Text(memory.label),
            ),
    );
  }
}

/// 只让设置区内的页面参与返回栈。切到其他分区时保留搜索、编辑器和列表位置。
class AndroidSettingsTab extends StatelessWidget {
  const AndroidSettingsTab({
    super.key,
    required this.navigatorKey,
    required this.showTimeline,
    required this.showBrowser,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final bool showTimeline;
  final bool showBrowser;

  @override
  Widget build(BuildContext context) {
    final shell = ShellScope.of(context);
    final section = shell.settingsSection;
    final pane = shell.settingsPane;
    final module = shell.settingsModule == null
        ? null
        : OndraRegistry.byId(shell.settingsModule!);
    void back() {
      FocusManager.instance.primaryFocus?.unfocus();
      navigatorKey.currentState?.pop();
    }

    return Navigator(
      key: navigatorKey,
      requestFocus: false,
      pages: [
        MaterialPage<void>(
          key: const ValueKey('settings-home'),
          child: AndroidSettingsHome(searching: shell.searchingSettings),
        ),
        if (section != null)
          MaterialPage<void>(
            key: ValueKey(section),
            child: MobilePageLayer(
              title: section.title,
              onBack: back,
              child: AndroidSettingsDirectory(section: section),
            ),
          ),
        if (pane != null)
          MaterialPage<void>(
            key: ValueKey(pane),
            child: ConsoleSheet(initialPane: pane, onClose: back),
          ),
        if (module != null)
          MaterialPage<void>(
            key: ValueKey(module.id),
            child: MobilePageLayer(
              title: module.label,
              onBack: back,
              child: Builder(builder: module.build),
            ),
          ),
        if (showBrowser)
          MaterialPage<void>(
            key: const ValueKey('settings-browser'),
            child: MobilePageLayer(
              title: browserClient.active == null ? '网页白名单' : '网页浏览',
              onBack: browserClient.active == null
                  ? back
                  : browserClient.backToList,
              child: const BrowserPage(),
            ),
          ),
        if (showTimeline)
          MaterialPage<void>(
            key: const ValueKey('settings-timeline'),
            child: TimelineStage(onClose: back),
          ),
      ],
      onDidRemovePage: (page) {
        if (page.key == const ValueKey('settings-timeline')) {
          shell.timelineOpen = false;
        } else if (page.key == const ValueKey('settings-browser')) {
          browserClient.close();
        } else if (pane != null && page.key == ValueKey(pane)) {
          shell.settingsOpen = false;
        } else if (module != null && page.key == ValueKey(module.id)) {
          shell.closeMobilePage();
        } else if (section != null && page.key == ValueKey(section)) {
          shell.settingsSection = null;
        }
      },
    );
  }
}
