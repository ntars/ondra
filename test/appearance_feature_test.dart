import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:ondra/app/prefs_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/appearance_data.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/appearance_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/maintenance_io.dart';

/// 用虚构角色验证外观存储的完整链路：卡色、封面 / 背景副本、指纹校验、
/// 并发保护与「清空全部数据」带走外观目录。
Future<Uint8List> _png(int width, int height, int shade) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(Color(0xff000000 | shade), BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Future<RoleAppearance> _open(String id) => loadImages(id, settings(id));

void main() {
  late Directory dir;
  late String root;
  late File prefs;
  late OndraMaintenance maintenance;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ondra-appearance-feature-');
    setPrefHome(dir.path);
    root = preferencesDirectory;
    prefs = File('$root/prefs.json');
    maintenance = OndraMaintenance(home: root, dataIsOffline: () => true);
  });

  tearDown(() {
    setPrefHome(null);
    dir.deleteSync(recursive: true);
  });

  testWidgets('卡色与封面/背景按角色保存、重读与还原', (tester) async {
    await tester.runAsync(() async {
      final cover = await _png(192, 64, 0x8dae72);
      final background = await _png(90, 160, 0x7a6fb1);
      writePref('persona.cardTone.luna', '1');
      final luna = settings('luna');
      expect(luna.invalid, isFalse);
      expect(luna.card.tone, 1);

      final saved = await save(
        'luna',
        luna,
        RoleAppearance(
          card: AppearanceLayer(tone: 1, image: cover),
          chat: AppearanceLayer(tone: 3, image: background),
        ),
        () => true,
      );
      // 保存期间写入的无关偏好必须被合并保留，而不是被覆盖丢弃。
      writePref('language', 'zh');
      expect(readPref('language'), 'zh');

      final reloaded = await _open('luna');
      expect(reloaded.card.image, cover);
      expect(reloaded.chat.image, background);
      expect(reloaded.chat.tone, 3);
      expect(
        jsonDecode(readPref('persona.appearance.luna')).keys,
        unorderedEquals(['cover', 'chat', 'chatTone']),
      );
      // 偏好里只存摘要和用途，不能泄漏绝对路径。
      expect(prefs.readAsStringSync(), isNot(contains(root)));

      final orion = await save(
        'orion',
        settings('orion'),
        RoleAppearance(
          card: AppearanceLayer(tone: 2, image: cover),
          chat: AppearanceLayer(image: background),
        ),
        () => true,
      );
      // 同一张图按角色 / 用途分开存放，引用互不相同。
      expect({saved.card.ref, saved.chat.ref, orion.card.ref, orion.chat.ref},
          hasLength(4));
      expect((await _open('orion')).card.image, cover);
      expect((await _open('orion')).chat.image, background);

      // 只还原封面：背景与卡色保持，封面引用与色值一并清掉。
      await save('luna', reloaded, RoleAppearance(
        card: const AppearanceLayer(),
        chat: reloaded.chat,
      ), () => true);
      final afterReset = await _open('luna');
      expect(afterReset.card.image, isNull);
      expect(afterReset.card.tone, isNull);
      expect(readPref('persona.cardTone.luna'), '');
      expect(afterReset.chat.image, background);
      expect((await _open('orion')).version, orion.version);
    });
  });

  testWidgets('缺图回退、非图片写入拒绝、并发变更不覆盖', (tester) async {
    await tester.runAsync(() async {
      final image = await _png(48, 72, 0x8dae72);
      final saved = await save(
        'luna',
        settings('luna'),
        RoleAppearance(card: AppearanceLayer(image: image)),
        () => true,
      );
      final copy = Directory(root)
          .listSync(recursive: true)
          .whereType<File>()
          .firstWhere((f) => f.path.endsWith('cover-${saved.card.ref}.png'));
      // 内容被替换后指纹对不上：回退为无图，而不是把损坏字节画出来。
      copy.writeAsBytesSync([0x89, 0x50, 0x4e, 0x47, 0, 0, 0, 0, 0, 0, 0, 0]);
      final broken = await _open('luna');
      expect(broken.card.missing, isTrue);
      expect(broken.card.image, isNull);

      // 非 PNG 字节在写入前就被拒绝，且偏好保持快照。
      final snapshot = prefs.readAsStringSync();
      await expectLater(
        save('luna', broken, RoleAppearance(card: AppearanceLayer(image: Uint8List(4)), chat: AppearanceLayer(image: Uint8List(0))), () => true),
        throwsFormatException,
      );
      expect(prefs.readAsStringSync(), snapshot);

      // 保存排队后角色色值被别处改动：本次提交作废，不覆盖新值。
      copy.writeAsBytesSync(image);
      final original = await _open('luna');
      final competing = save(
        'luna',
        original,
        RoleAppearance(card: AppearanceLayer(tone: 4, image: await _png(32, 32, 0x7a6fb1))),
        () => true,
      );
      writePref('persona.cardTone.luna', '2');
      await expectLater(competing, throwsStateError);
      expect(readPref('persona.cardTone.luna'), '2');
      expect((await _open('luna')).card.image, image);
    });
  });

  testWidgets('清空全部数据会删掉外观目录，清缓存不动它', (tester) async {
    await tester.runAsync(() async {
      final image = await _png(64, 36, 0x8dae72);
      await save('luna', settings('luna'), RoleAppearance(
        card: AppearanceLayer(image: image),
        chat: AppearanceLayer(image: image),
      ), () => true);
      final appearance = Directory('$root/appearance');
      expect(appearance.existsSync(), isTrue);

      expect((await maintenance.clearCache()).ok, isTrue);
      expect(appearance.existsSync(), isTrue);

      final result = await maintenance.wipeAll();
      expect(result.ok, isTrue);
      expect(appearance.existsSync(), isFalse);
      expect(prefs.existsSync(), isFalse);
    });
  });

  test('备份与设备迁移规则排除外观目录，同时保留凭据排除', () {
    final backup = File('android/app/src/main/res/xml/backup_rules.xml')
        .readAsStringSync();
    final extraction = File(
      'android/app/src/main/res/xml/data_extraction_rules.xml',
    ).readAsStringSync();
    expect(backup, contains('app_flutter/.ondra/appearance'));
    expect(backup, contains('app_flutter/.ondra/dsh/.credentials.yaml'));
    expect(
      RegExp('app_flutter/.ondra/appearance').allMatches(extraction).length,
      2,
      reason: '云端备份和设备迁移都要排除外观目录',
    );
  });
}
