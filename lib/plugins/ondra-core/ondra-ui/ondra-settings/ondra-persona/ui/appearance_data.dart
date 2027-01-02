import 'dart:typed_data';
import 'dart:ui' show Color;

const cardTones = <Color>[
  Color(0xff9bb8da),
  Color(0xff83bfae),
  Color(0xffcfb29b),
  Color(0xffbdabdb),
  Color(0xffdca7b1),
];

const toneNames = ['雾蓝', '青绿', '杏色', '淡紫', '浅粉'];

class AppearanceLayer {
  const AppearanceLayer({this.tone, this.image, this.ref});

  final int? tone;
  final Uint8List? image;
  final String? ref;
  bool get missing => ref != null && image == null;
  Color? get color => tone == null ? null : cardTones[tone!];
}

class RoleAppearance {
  const RoleAppearance({
    this.card = const AppearanceLayer(),
    this.chat = const AppearanceLayer(),
    this.invalid = false,
    this.version,
  });

  final bool invalid;
  final (String, String, String?, String?)? version;
  final AppearanceLayer card;
  final AppearanceLayer chat;
}
