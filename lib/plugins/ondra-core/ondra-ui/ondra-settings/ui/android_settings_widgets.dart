import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../design/glyph.dart';
import '../../../../../design/primitives.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../ui/mobile_page_layer.dart';

/// 设置首页和详情共用留白、分组和滚动方式。外层壳负责键盘和系统安全区。
class AndroidSettingsList extends StatelessWidget {
  const AndroidSettingsList({
    super.key,
    this.home = false,
    required this.child,
  });

  final bool home;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return ColoredBox(
      color: s.dark ? s.content : s.shell,
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(top: home ? 0 : 12, bottom: 24),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: child,
          ),
        ),
      ),
    );
  }
}

class AndroidSettingsGroup extends StatelessWidget {
  const AndroidSettingsGroup({
    super.key,
    this.title,
    this.trailing,
    this.dividerInset = 16,
    required this.children,
  });

  final String? title;
  final Widget? trailing;
  final double dividerInset;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              trailing == null ? 16 : 4,
              12,
              trailing == null ? 10 : 0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title!,
                      style: ondraText(
                        OndraType.title,
                        weight: OndraWeight.control,
                        color: s.ink,
                        height: 22 / 16,
                      ),
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(OndraRadius.xl),
            child: ColoredBox(
              color: s.surface,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      Divider(
                        indent: dividerInset,
                        height: 1,
                        thickness: 1 / MediaQuery.devicePixelRatioOf(context),
                        endIndent: 16,
                        color: s.lineCard,
                      ),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 标题和说明在左侧换行，当前值和调整控件始终在右侧。
class AndroidSettingTile extends StatelessWidget {
  const AndroidSettingTile({
    super.key,
    required this.title,
    this.leading,
    this.description,
    this.diagnostic,
    this.value,
    this.action,
    this.onTap,
    this.chevron = false,
    this.prominent = false,
    this.destructive = false,
  });

  final String title;
  final Widget? leading;
  final String? description;
  final String? diagnostic;
  final String? value;
  final Widget? action;
  final VoidCallback? onTap;
  final bool chevron;
  final bool prominent;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final detail = description;
    final reading = value;
    final tile = Container(
      constraints: const BoxConstraints(minHeight: 58),
      padding: EdgeInsets.symmetric(
        horizontal: prominent ? 18 : 16,
        vertical: prominent ? 14 : (detail == null && diagnostic == null ? 3 : 13),
      ),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 14)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: prominent ? 2 : null,
                    overflow: prominent ? TextOverflow.ellipsis : null,
                    style: ondraText(
                      prominent ? OndraType.pageTitle : OndraType.title,
                      weight: prominent ? OndraWeight.strong : OndraWeight.body,
                      height: prominent ? 26 / 20 : 22 / 16,
                      color: destructive ? OndraColor.danger : s.ink,
                    ),
                  ),
                  if (detail != null && detail.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        detail,
                        style: ondraText(
                          OndraType.body,
                          color: s.ink60,
                          height: 1.5,
                        ),
                      ),
                    ),
                  if (diagnostic case final text?)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        text,
                        style: ondraText(
                          OndraType.meta,
                          color: s.ink60,
                          height: 17 / 12,
                        ),
                      ),
                    ),
                  if (reading != null && action != null)
                    Text(
                      reading,
                      style: ondraText(
                        OndraType.control,
                        color: s.ink60,
                        height: 20 / 14,
                      ),
                    ),
                ],
              ),
            ),
            if (action != null || reading != null) ...[
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: BoxConstraints(
                  // 可操作的控件需要为触摸保留空间，纯文本值可以折行。
                  maxWidth:
                      box.maxWidth *
                      (action != null ? .60 : (leading == null ? .42 : .34)),
                ),
                child:
                    action ??
                    Text(
                      reading!,
                      textAlign: TextAlign.end,
                      style: ondraText(
                        OndraType.control,
                        color: s.ink60,
                        height: 20 / 14,
                      ),
                    ),
              ),
            ],
            if (chevron) ...[
              const SizedBox(width: 6),
              Glyph(Glyphs.chevronRight, color: s.ink40, size: 16),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return tile;
    final pressable = OndraPressable(
      onTap: onTap,
      scale: false,
      radius: 0,
      child: tile,
    );
    if (action is Switch) return MergeSemantics(child: pressable);
    return Semantics(button: true, child: pressable);
  }
}

class AndroidChoiceTile extends StatelessWidget {
  const AndroidChoiceTile({
    super.key,
    required this.title,
    this.description,
    this.diagnostic,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final String title;
  final String? description;
  final String? diagnostic;
  final List<String> options;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => AndroidSettingTile(
    title: title,
    value: options[selected],
    diagnostic: diagnostic,
    chevron: true,
    onTap: () async {
      final result = await showAndroidOptions<int>(
        context,
        title: title,
        description: description,
        options: options.asMap(),
        selected: selected,
      );
      if (result != null && context.mounted) onChanged(result);
    },
  );
}

/// 选项和输入表单使用设置分区的 Navigator。返回或切到其他分区都不影响主底栏。
Future<T?> showAndroidOptions<T>(
  BuildContext context, {
  required String title,
  String? description,
  required Map<T, String> options,
  required T? selected,
}) => Navigator.of(context).push<T>(
  MaterialPageRoute<T>(
    builder: (context) => MobilePageLayer(
      title: title,
      onBack: () => Navigator.pop(context),
      child: AndroidSettingsList(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AndroidSettingsGroup(
              children: [
                for (final option in options.entries)
                  Semantics(
                    selected: option.key == selected,
                    inMutuallyExclusiveGroup: true,
                    child: AndroidSettingTile(
                      title: option.value,
                      action: selected == option.key
                          ? Glyph(
                              Glyphs.check,
                              color: OndraSkin.of(context).ink,
                              size: 21,
                            )
                          : null,
                      onTap: () => Navigator.pop(context, option.key),
                    ),
                  ),
              ],
            ),
            if (description != null) AndroidSettingsNote(description),
          ],
        ),
      ),
    ),
  ),
);

class AndroidSettingsNote extends StatelessWidget {
  const AndroidSettingsNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
    child: Text(
      text,
      style: ondraText(
        OndraType.meta,
        color: OndraSkin.of(context).ink60,
        height: 18 / 12,
      ),
    ),
  );
}

/// 表单与设置列表共享相同的标题栏，键盘弹出后保存按钮也可滚入视野。
class AndroidSettingsForm extends StatelessWidget {
  const AndroidSettingsForm({
    super.key,
    required this.title,
    required this.child,
    required this.submitLabel,
    required this.onSubmit,
  });
  final String title;
  final Widget child;
  final String submitLabel;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return MobilePageLayer(
      title: title,
      onBack: () => Navigator.pop(context),
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 584),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                child,
                const SizedBox(height: 18),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    backgroundColor: s.ink,
                    foregroundColor: s.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(OndraRadius.lg),
                    ),
                  ),
                  onPressed: onSubmit,
                  child: Text(submitLabel, style: ondraText(16, weight: 500)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
