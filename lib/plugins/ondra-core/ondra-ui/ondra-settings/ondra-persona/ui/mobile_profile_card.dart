import 'package:material_ui/material_ui.dart' hide Text;

import 'package:ondra/app/background_startup.dart';
import 'package:ondra/app/data_maintenance.dart';
import 'package:ondra/app/i18n.dart';
import 'package:ondra/design/motion.dart';
import 'package:ondra/design/skin.dart';
import 'package:ondra/design/text_i18n.dart';
import 'package:ondra/design/tokens.dart';

import '../../../contracts/persona_model.dart';
import '../../../ondra-chat/ui/android_persona_switch.dart';
import '../../ui/console_sheet.dart';
import 'mobile_appearance.dart';
import 'mobile_appearance_editor.dart';
import 'mobile_persona_avatar.dart';
import 'persona_client.dart';

/// 安卓资料卡：封面或底色向下铺满整张卡，头像外圈跟随卡色。
/// 先关闭资料卡，再由聊天页决定是否进入角色设置。
Future<bool?> showAndroidProfileCard(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    constraints: const BoxConstraints(maxWidth: 500),
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    sheetAnimationStyle: OndraMotion.disabled(context)
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: Duration(milliseconds: 210),
            reverseDuration: OndraMotion.hover,
          ),
    builder: (context) => ColoredBox(
      color: OndraSkin.of(context).surface,
      child: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            personaClient,
            androidPersonaSwitch,
            dataMaintenance,
            mobileStartupPending,
            mobileAppearances,
          ]),
          builder: (context, _) {
            final owner = personaClient.chatPersona;
            return _ProfileCard(key: ValueKey(owner.id), owner: owner);
          },
        ),
      ),
    ),
  );
}

class _ProfileCard extends StatefulWidget {
  const _ProfileCard({super.key, required this.owner});
  final OndraPersona owner;

  @override
  State<_ProfileCard> createState() => _ProfileCardState();
}

class _ProfileCardState extends State<_ProfileCard> {
  bool _choosing = false;
  bool _choosingChat = false;

  Widget _actions(OndraSkin s, bool editing, int tone) {
    void toggleColors() => setState(() {
      _choosingChat = false;
      _choosing = !_choosing;
    });
    void openChat() => setState(() {
      _choosing = false;
      _choosingChat = true;
    });
    void settings() => Navigator.pop(context, true);
    final style = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      minimumSize: const Size(48, 48),
    );
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        children: [
          if (editing)
            TextButton.icon(
              style: style,
              onPressed: mobileAppearances.loading ? null : toggleColors,
              icon: CircleAvatar(backgroundColor: cardTones[tone], radius: 8),
              label: Text('个性外观', style: ondraText(15, color: s.ink80)),
            ),
          if (editing)
            TextButton.icon(
              style: style,
              onPressed: mobileAppearances.loading ? null : openChat,
              icon: Icon(Icons.wallpaper_outlined, size: 18, color: s.ink80),
              label: Text('聊天背景', style: ondraText(15, color: s.ink80)),
            ),
          TextButton.icon(
            style: style,
            onPressed: settings,
            iconAlignment: IconAlignment.end,
            icon: Icon(Icons.chevron_right_rounded, size: 20, color: s.ink60),
            label: Text(
              '角色设置',
              style: ondraText(15, color: s.ink, weight: 550),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final owner = widget.owner;
    final editing = ConsoleSheet.canEditProfile(owner);
    final card = mobileAppearances.forRole(owner.id).card;
    final tone = card.tone ?? 0;
    final cover = card.image;
    if (_choosing || _choosingChat) {
      return Material(
        color: s.surface,
        child: SingleChildScrollView(
          primary: false,
          child: MobileAppearanceEditor(
            owner: owner,
            initialChat: _choosingChat,
            onClose: () => setState(() {
              _choosing = false;
              _choosingChat = false;
            }),
          ),
        ),
      );
    }
    final ring = card.color ?? s.ink45;
    final layer = AppearanceLayer(tone: card.tone, image: cover);
    return Material(
      key: const ValueKey('android-profile-card'),
      color: s.surface,
      clipBehavior: Clip.none,
      child: SizedBox(
        width: double.infinity,
        child: SingleChildScrollView(
          primary: false,
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(child: AppearanceBackdrop(layer: layer)),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 48,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Align(
                          alignment: Alignment.topCenter,
                          child: Container(
                            margin: const EdgeInsets.only(top: 10),
                            height: 4,
                            width: 34,
                            decoration: BoxDecoration(
                              color: cover == null ? s.ink25 : s.surface,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          right: 4,
                          child: IconButton(
                            tooltip: t('关闭'),
                            style: cover == null
                                ? null
                                : IconButton.styleFrom(
                                    backgroundColor: s.surface,
                                    foregroundColor: s.ink,
                                  ),
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            PersonaToneRing(
                              color: ring,
                              child: MobilePersonaAvatar(
                                persona: owner,
                                size: 64,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    owner.name,
                                    style: ondraText(
                                      22,
                                      color: s.ink,
                                      weight: 600,
                                    ),
                                  ),
                                  if (owner.tagline.isNotEmpty)
                                    Text(
                                      owner.tagline,
                                      style: ondraText(
                                        15,
                                        color: s.ink85,
                                        height: 1.55,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (editing) ...[
                          const SizedBox(height: 6),
                          Divider(color: s.line, height: 1),
                          const SizedBox(height: 2),
                          _actions(s, editing, tone),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
