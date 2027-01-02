import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../../app/avatar.dart';
import '../../../../../../design/skin.dart';
import '../../../../../../design/text_i18n.dart';
import '../../../../../../design/tokens.dart';
import '../../../contracts/persona_model.dart';

/// 角色卡色外圈：外圈与头像之间留一圈表面色，照片、默认图和首字都适用。
class PersonaToneRing extends StatelessWidget {
  const PersonaToneRing({
    super.key,
    required this.color,
    required this.child,
    this.thickness = 3,
    this.gap = 2,
  });

  final Color? color;
  final Widget child;
  final double thickness;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final ring = color;
    if (ring == null) return child;
    final s = OndraSkin.of(context);
    return Container(
      padding: EdgeInsets.all(thickness + gap),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: s.surface,
        border: Border.all(color: ring, width: thickness),
      ),
      child: child,
    );
  }
}

/// 内置角色沿用可编辑头像，导入的人设在聊天与设置中都以名字首字标识。
class MobilePersonaAvatar extends StatelessWidget {
  const MobilePersonaAvatar({super.key, required this.persona, this.size = 32});
  final OndraPersona persona;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return persona.builtIn
        ? OndraAvatar(size: size)
        : Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: s.accentWashStrong,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                persona.name.characters.take(1).toString(),
                style: ondraText(size / 2, weight: 600, color: s.ink),
              ),
            ),
          );
  }
}
