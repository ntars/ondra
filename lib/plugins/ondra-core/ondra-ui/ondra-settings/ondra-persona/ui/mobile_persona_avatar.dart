import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../../app/avatar.dart';
import '../../../../../../design/skin.dart';
import '../../../../../../design/text_i18n.dart';
import '../../../../../../design/tokens.dart';
import '../../../contracts/persona_model.dart';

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
