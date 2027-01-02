import 'package:flutter/services.dart' show PlatformException;
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:ondra/app/background_startup.dart';
import 'package:ondra/app/data_maintenance.dart';
import 'package:ondra/app/i18n.dart';
import 'package:ondra/design/skin.dart';
import 'package:ondra/design/text_i18n.dart';
import 'package:ondra/design/tokens.dart';

import '../../../contracts/persona_model.dart';
import '../../../ondra-chat/ui/android_persona_switch.dart';
import '../../ui/console_sheet.dart';
import 'appearance_pick.dart';
import 'mobile_appearance.dart';
import 'persona_client.dart';

class MobileAppearanceEditor extends StatefulWidget {
  const MobileAppearanceEditor({
    super.key,
    required this.owner,
    required this.onClose,
    this.initialChat = false,
  });
  final OndraPersona owner;
  final VoidCallback onClose;
  final bool initialChat;

  @override
  State<MobileAppearanceEditor> createState() => _MobileAppearanceEditorState();
}

class _MobileAppearanceEditorState extends State<MobileAppearanceEditor> {
  late final _original = mobileAppearances.forRole(widget.owner.id);
  late AppearanceLayer _card = _original.card;
  late AppearanceLayer _chat = _original.chat;
  late bool _editingChat = widget.initialChat;
  bool _picking = false;
  bool _saving = false;
  bool get _busy => _saving || _picking;
  bool _expired = false;
  String? _error;

  final _identity = Listenable.merge([
    personaClient,
    androidPersonaSwitch,
    dataMaintenance,
    mobileStartupPending,
  ]);

  @override
  void initState() {
    super.initState();
    _identity.addListener(_checkOwner);
  }

  // 即使两个通知间没有重绘，切出再切回也要丢弃先前的选择结果。
  void _checkOwner() {
    if (!_expired && !ConsoleSheet.canEditProfile(widget.owner)) {
      setState(() => _expired = true);
    }
  }

  @override
  void dispose() {
    _identity.removeListener(_checkOwner);
    super.dispose();
  }

  bool get _valid =>
      mounted &&
      !_expired &&
      ModalRoute.of(context)?.isCurrent == true &&
      ConsoleSheet.canEditProfile(widget.owner);

  void _change(AppearanceLayer layer) {
    setState(() {
      _error = null;
      if (_editingChat) {
        _chat = layer;
      } else {
        _card = layer;
      }
    });
  }

  Future<void> _pick() async {
    if (_busy || !_valid) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final bytes = await pickAppearanceImage();
      if (bytes == null || bytes.isEmpty || !_valid) return;
      _change(
        AppearanceLayer(
          tone: _editingChat ? _chat.tone : _card.tone,
          image: bytes,
        ),
      );
    } on PlatformException catch (e) {
      if (_valid) setState(() => _error = e.message ?? '图片无法打开，请换一张。');
    } catch (_) {
      if (_valid) setState(() => _error = '图片无法打开，请换一张。');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _apply() async {
    if (_busy || !_valid) return;
    setState(() => _saving = true);
    try {
      await mobileAppearances.apply(
        widget.owner.id,
        _original,
        RoleAppearance(card: _card, chat: _chat),
        () => _valid,
      );
    } catch (_) {
      if (_valid) setState(() => _error = '保存失败，原外观已保留。');
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (_valid) widget.onClose();
  }

  Widget _preview(OndraSkin s, AppearanceLayer current) {
    final tone = current.color ?? cardTones.first;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: _editingChat
            ? ChatBackground(
                layer: current,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.all(12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: s.surface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text('消息预览', style: ondraText(15, color: s.ink)),
                  ),
                ),
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      tone.withValues(alpha: .55),
                      tone.withValues(alpha: .14),
                    ],
                  ),
                ),
                child: current.image == null
                    ? null
                    : AppearanceImage(current.image!),
              ),
      ),
    );
  }

  // 系统操作、选中和焦点统一中性灰；自选卡色与背景仍是彩色。
  ColorScheme _neutralScheme(ColorScheme base, OndraSkin s) => base.copyWith(
    primary: s.androidSurface,
    onPrimary: s.androidSurfaceInk,
    primaryContainer: s.androidSurface,
    onPrimaryContainer: s.androidSurfaceInk,
    secondaryContainer: s.navigationSelection,
    onSecondaryContainer: s.ink,
    outline: s.line,
    outlineVariant: s.line,
    surfaceTint: const Color(0x00000000),
  );

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final current = _editingChat ? _chat : _card;
    final selection = current.image != null
        ? (_editingChat ? '已选背景图' : '已选封面')
        : current.tone == null
        ? '默认'
        : toneNames[current.tone!];
    final style = TextButton.styleFrom(
      foregroundColor: s.ink,
      minimumSize: const Size(48, 48),
    );
    if (_expired || _original.invalid) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_expired ? '角色已变更，请重新打开。' : '无法读取外观偏好，未更改原设置。'),
          TextButton(
            onPressed: widget.onClose,
            style: style,
            child: const Text('返回'),
          ),
        ],
      );
    }
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              widget.owner.name,
              style: ondraText(18, weight: 600, color: s.ink),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              for (final chat in [false, true])
                ChoiceChip(
                  selected: _editingChat == chat,
                  showCheckmark: true,
                  label: Text(chat ? '聊天背景' : '资料卡'),
                  onSelected: _busy
                      ? null
                      : (_) => setState(() {
                          _editingChat = chat;
                          _error = null;
                        }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          AspectRatio(
            aspectRatio: _editingChat
                ? 3
                : MediaQuery.sizeOf(context).width.clamp(0.0, 500.0) /
                      mobileCoverHeight(context),
            child: _preview(s, current),
          ),
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              _saving
                  ? '正在保存…'
                  : _picking
                  ? '正在读取图片…'
                  : selection,
              style: ondraText(15, weight: 550, color: s.ink),
            ),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              for (final (index, color) in cardTones.indexed)
                IconButton(
                  isSelected: current.image == null && current.tone == index,
                  tooltip: t(toneNames[index]),
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    minWidth: 48,
                  ),
                  onPressed: _busy
                      ? null
                      : () => _change(AppearanceLayer(tone: index)),
                  icon: CircleAvatar(
                    radius: 16,
                    backgroundColor: color,
                    child: current.image == null && current.tone == index
                        ? const Icon(
                            Icons.check_rounded,
                            color: Color(0xff151b24),
                            size: 22,
                          )
                        : null,
                  ),
                ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton.icon(
                style: style,
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.photo_outlined, size: 20),
                label: Text(_editingChat ? '选背景图' : '选封面'),
              ),
              TextButton(
                style: style,
                onPressed: _busy
                    ? null
                    : () => _change(const AppearanceLayer()),
                child: const Text('还原默认'),
              ),
            ],
          ),
          Text(
            _editingChat ? '只改变这个角色的聊天背景。' : '底色也用于头像细圈。选封面会保留圈色。',
            style: ondraText(14, color: s.ink80, height: 1.45),
          ),
          Text(
            '图片仅保存在本机，换机后请重新选择。',
            style: ondraText(14, color: s.ink80, height: 1.45),
          ),
          if (current.missing)
            Semantics(
              liveRegion: true,
              child: Text(
                _editingChat ? '背景图不可用，请重新选择。' : '封面不可用，请重新选择。',
                style: ondraText(14, color: s.ink),
              ),
            ),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: ondraText(15, weight: 600, color: s.ink),
              ),
            ),
          const SizedBox(height: 12),
          Divider(height: 1, color: s.line),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton(
                style: style,
                onPressed: _saving ? null : widget.onClose,
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
                onPressed: _busy ? null : _apply,
                child: const Text('应用'),
              ),
            ],
          ),
        ],
      ),
    );
    return Theme(
      data: Theme.of(
        context,
      ).copyWith(colorScheme: _neutralScheme(Theme.of(context).colorScheme, s)),
      child: content,
    );
  }
}
