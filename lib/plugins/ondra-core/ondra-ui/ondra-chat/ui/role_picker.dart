import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../app/i18n.dart';
import '../../../../../design/dialog.dart';
import '../../../../../design/glyph.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../ondra-settings/ondra-persona/ui/persona_client.dart';
import 'role_inbox.dart';

class ChatRoleTitle extends StatelessWidget {
  const ChatRoleTitle({super.key});

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([personaClient, roleInbox]),
      builder: (context, _) {
        final title = Text(
          ondraPersonaName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ondraText(
            OndraType.title,
            weight: OndraWeight.control,
            color: s.ink,
            height: 22 / 16,
          ),
        );
        if (!personaClient.supportsHotSwitch ||
            personaClient.packs.length < 2) {
          return title;
        }
        return Align(
          alignment: Alignment.centerLeft,
          child: Tooltip(
            message: OndraI18nScope.translate(context, '切换角色'),
            child: TextButton(
              key: const ValueKey('chat-role-menu'),
              style: TextButton.styleFrom(
                foregroundColor: s.ink85,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 36),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              onPressed: personaClient.selecting
                  ? null
                  : () => OndraDialog.show<void>(context, const RolePicker()),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: title),
                  const SizedBox(width: 5),
                  if (personaClient.selecting)
                    SizedBox.square(
                      dimension: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: s.ink60,
                      ),
                    )
                  else
                    Glyph(Glyphs.chevronDown, size: 14, color: s.ink60),
                  if (roleInbox.total > 0) _Unread(roleInbox.total),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Unread extends StatelessWidget {
  const _Unread(this.count);
  final int count;
  @override
  Widget build(BuildContext context) {
    final skin = OndraSkin.of(context);
    return Semantics(
      label: OndraI18nScope.translate(context, '{n} 条未读消息', {'n': count}),
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.only(left: 7),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: skin.ink,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          count > 99 ? '99+' : '$count',
          style: ondraText(11, color: skin.surface, height: 1.2, weight: 500),
        ),
      ),
    );
  }
}

class RolePicker extends StatefulWidget {
  const RolePicker({super.key, this.personas, this.inbox});
  final PersonaClient? personas;
  final RoleInbox? inbox;
  @override
  State<RolePicker> createState() => _RolePickerState();
}

class _RolePickerState extends State<RolePicker> {
  String _query = '';
  String? _error;
  late final _personas = widget.personas ?? personaClient;
  late final _inbox = widget.inbox ?? roleInbox;

  Future<void> _select(String id) async {
    if (_personas.selecting) return;
    if (id == _personas.active.id) {
      OndraDialog.close(context);
      return;
    }
    setState(() => _error = null);
    final result = await _personas.switchTo(id);
    if (!mounted) return;
    if (result.ok) {
      OndraDialog.close(context);
      return;
    }
    setState(() => _error = result.message);
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_personas, _inbox]),
      builder: (context, _) {
        final packs = _personas.packs
            .where(
              (p) => '${p.name} ${p.displayName} ${p.id}'
                  .toLowerCase()
                  .contains(_query),
            )
            .toList();
        return OndraDialog(
          title: '切换角色',
          width: 394,
          content: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_personas.packs.length > 5) ...[
                  TextField(
                    autofocus: true,
                    onChanged: (v) =>
                        setState(() => _query = v.trim().toLowerCase()),
                    onSubmitted: (_) {
                      if (packs.length == 1) _select(packs.single.id);
                    },
                    style: ondraText(
                      OndraType.body,
                      color: s.ink,
                      height: 19 / 13,
                    ),
                    decoration: InputDecoration(
                      prefixIcon: Padding(
                        padding: const EdgeInsets.all(11),
                        child: Glyph(Glyphs.search, size: 15, color: s.ink60),
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 37,
                        minHeight: 37,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      isDense: true,
                      filled: true,
                      fillColor: s.fill,
                      hintText: OndraI18nScope.translate(
                        context,
                        '搜索 {n} 个角色',
                        {'n': _personas.packs.length},
                      ),
                      hintStyle: ondraText(
                        OndraType.body,
                        color: s.ink45,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (packs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      '没有匹配的角色',
                      style: ondraText(
                        OndraType.body,
                        color: s.ink60,
                        height: 19 / 13,
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: (MediaQuery.sizeOf(context).height * .48)
                          .clamp(120, 390)
                          .toDouble(),
                    ),
                    child: ListView.builder(
                      primary: false,
                      shrinkWrap: true,
                      itemCount: packs.length,
                      itemBuilder: (context, index) {
                        final pack = packs[index];
                        final active = pack.id == _personas.active.id;
                        final status = _inbox[pack.id];
                        final selecting = pack.id == _personas.selectingId;
                        final caption = selecting || status.starting
                            ? '正在连接…'
                            : status.busy
                            ? '正在回复'
                            : status.error ??
                                  (active
                                      ? '当前对话'
                                      : status.muted
                                      ? '已暂停后台活动'
                                      : status.online
                                      ? '后台在线'
                                      : '待机');
                        final duplicate =
                            _personas.packs
                                .where((p) => p.name == pack.name)
                                .length >
                            1;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Material(
                            color: active ? s.fillSelected : Colors.transparent,
                            borderRadius: BorderRadius.circular(11),
                            child: InkWell(
                              key: ValueKey('chat-role-${pack.id}'),
                              borderRadius: BorderRadius.circular(11),
                              onTap: _personas.selecting
                                  ? null
                                  : () => _select(pack.id),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 9,
                                  horizontal: 11,
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 17,
                                      backgroundColor: active ? s.ink : s.fill,
                                      child: Text(
                                        pack.name.characters.firstOrNull ?? '·',
                                        style: ondraText(
                                          14,
                                          color: active ? s.surface : s.ink85,
                                          weight: 500,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            pack.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ondraText(
                                              14,
                                              color: s.ink,
                                              weight: 500,
                                            ),
                                          ),
                                          Text(
                                            duplicate
                                                ? '${OndraI18nScope.translate(context, caption)} · ${pack.id}'
                                                : caption,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ondraText(
                                              11,
                                              color: s.ink60,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (selecting)
                                      SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 1.5,
                                          color: s.ink60,
                                        ),
                                      )
                                    else if (active)
                                      Glyph(
                                        Glyphs.check,
                                        size: 17,
                                        color: s.ink85,
                                      )
                                    else if (status.unread > 0)
                                      _Unread(status.unread),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(_error!, style: ondraText(12, color: s.ink80)),
                  ),
              ],
            ),
          ),
          actions: const [OndraDialogButton(label: '关闭')],
        );
      },
    );
  }
}
