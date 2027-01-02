import 'appearance_data.dart';

RoleAppearance settings(String id) => const RoleAppearance(invalid: true);
Future<RoleAppearance> loadImages(String id, RoleAppearance current) async =>
    current;
Future<RoleAppearance> save(
  String id,
  RoleAppearance original,
  RoleAppearance next,
  bool Function() valid,
) => throw UnsupportedError('Android only');
