import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/app/background_startup.dart';
import 'package:ondra/app/data_maintenance.dart';
import 'package:ondra/app/keychain.dart';
import 'package:ondra/app/ondra_app.dart';
import 'package:ondra/app/platform_actions.dart';
import 'package:ondra/app/prefs_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/android_persona_switch.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_page.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/persona_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/profile_config_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_body.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/chassis.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/shell_state.dart';

/// 组件级定向验证：真实 `dart:ui` 解码 + 内存虚构人设 + mock 文档选择器。
///
/// 覆盖：有效图选封面并应用后重开能读到同一张，取消选图不写偏好、不产文件，
/// 坏图只出提示不吞异常，有效图结果迟到而角色已切换时不串写。
const _documents = MethodChannel('ondra/documents');
const names = {'first': '第一位角色的长名字', 'second': '第二位', 'third': '第三位'};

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

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  late Directory dir;
  List<String>? pickResult;
  Completer<void>? pickGate;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ondra-appearance-flow-');
    setPrefHome(dir.path);
    pickResult = null;
    pickGate = null;
    final revisions = statusRevisions;
    statusRevisions = () => Stream.value((
      database: 0,
      memory: 0,
      emotion: 0,
      files: 0,
      sessions: 0,
      backups: 0,
    ));
    final originalMemory = memoryRevisions;
    memoryRevisions = statusRevisions;
    final oldLoader = statusSnapshotLoader;
    statusSnapshotLoader = ({revision, previous}) async => StatusSnapshot.empty;
    final previousProbe = Keychain.existsProbe;
    Keychain.existsProbe = (_) async => false;
    PlatformActions.probe = const PlatformActionsProbe();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_documents, (call) async {
          if (call.method != 'pick') return null;
          if (pickGate != null) await pickGate!.future;
          return pickResult;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_documents, null);
      statusRevisions = revisions;
      memoryRevisions = originalMemory;
      statusSnapshotLoader = oldLoader;
      mobileStartupPending.value = false;
      PlatformActions.probe = null;
      Keychain.existsProbe = previousProbe;
      setPrefHome(null);
      dir.deleteSync(recursive: true);
    });
  });

  Future<ShellState> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 32, bottom: 20);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    writePref('onboardingDone', '1');
    await tester.pumpWidget(const OndraApp());
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();
    mobileStartupPending.value = false;
    return ShellScope.of(tester.element(find.byType(OndraChassis)));
  }

  Future<void> setupPersonas(WidgetTester tester) async {
    final bundle = {
      'assets/personas/index.json': jsonEncode({
        'packs': names.keys.toList(),
        'builtIn': names.keys.toList(),
        'default': 'first',
      }),
      for (final id in names.keys) ...{
        'assets/personas/$id/meta.json': jsonEncode({
          'slug': id,
          'name': names[id],
        }),
        'assets/personas/$id/SKILL.md': '# $id',
      },
    };
    final messenger = tester.binding.defaultBinaryMessenger;
    final config = File('${dir.path}/cordis.patch.yml')
      ..writeAsStringSync(
        '- insert:\n    - id: ondra-persona-loader\n      name: persona-loader\n      config:\n        active-persona: first\n',
      );
    debugProfileConfigFileOverride = config.path;
    addTearDown(() => debugProfileConfigFileOverride = null);
    messenger.setMockMessageHandler('flutter/assets', (data) async {
      final key = utf8.decode(
        data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      return ByteData.sublistView(utf8.encode(bundle[key]!));
    });
    try {
      await personaClient.load();
      if (personaClient.active.id != 'first') {
        await personaClient.switchTo('first');
      }
      personaClient.bindChat(personaClient.active.id);
      personaClient.markKernelApplied(personaClient.configurationRevision);
    } finally {
      messenger.setMockMessageHandler('flutter/assets', null);
      for (final key in bundle.keys) {
        rootBundle.evict(key);
      }
    }
  }

  Future<void> openEditor(WidgetTester tester) async {
    await tester.tap(find.byTooltip('查看${names['first']}的资料'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('android-profile-card')), findsOneWidget);
    await tester.tap(find.text('个性外观'));
    await tester.pumpAndSettle();
    expect(find.text('选封面'), findsOneWidget);
  }

  String readPrefs() {
    final file = File('$preferencesDirectory/prefs.json');
    return file.existsSync() ? file.readAsStringSync() : '';
  }

  /// 真实 `dart:ui` 每次异步跳都要真实事件循环送回来；fake async 下每轮
  /// `runAsync(delay) + pump()` 只能前进一步，所以多跑几轮把解码链路推完。
  Future<void> drain(WidgetTester tester, {int rounds = 12}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
  }

  testWidgets('有效图选封面、应用后重开读回同一张', (tester) async {
    late Uint8List png;
    await tester.runAsync(() async {
      png = await _png(96, 64, 0x8dae72);
    });
    final path = '${dir.path}/cover.png';
    File(path).writeAsBytesSync(png);
    pickResult = [path];
    await setupPersonas(tester);
    await start(tester);
    await openEditor(tester);
    await tester.tap(find.text('选封面'));
    await tester.pump();
    await drain(tester);
    await tester.pumpAndSettle();
    expect(find.text('已选封面'), findsOneWidget, reason: '缺陷版本会显示解码失败提示');
    await tester.tap(find.text('应用'));
    await tester.pump();
    await drain(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('android-profile-card')), findsOneWidget);
    expect(readPrefs(), contains('persona.appearance.first'));
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    // 重开编辑器：同一张封面从磁盘读回。
    await openEditor(tester);
    expect(find.text('已选封面'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('取消选图不写偏好、不产文件', (tester) async {
    pickResult = const <String>[];
    await setupPersonas(tester);
    await start(tester);
    final before = readPrefs();
    await openEditor(tester);
    expect(find.text('默认'), findsOneWidget);
    await tester.tap(find.text('选封面'));
    await tester.pumpAndSettle();
    expect(find.text('已选封面'), findsNothing);
    expect(find.text('默认'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('android-profile-card')), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(readPrefs(), before);
    expect(readPrefs(), isNot(contains('persona.appearance.')));
    expect(Directory('$preferencesDirectory/appearance').existsSync(), isFalse);
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('坏图只出提示、不吞异常也不写盘', (tester) async {
    final bad = File('${dir.path}/bad.png')
      ..writeAsBytesSync([0x89, 0x50, 0x4e, 0x47, 0, 0, 0, 0]);
    pickResult = [bad.path];
    await setupPersonas(tester);
    await start(tester);
    await openEditor(tester);
    await tester.tap(find.text('选封面'));
    await tester.pump();
    await drain(tester);
    await tester.pumpAndSettle();
    expect(find.text('图片无法打开，请换一张。'), findsOneWidget);
    expect(find.text('已选封面'), findsNothing);
    expect(readPrefs(), isNot(contains('persona.appearance.')));
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('有效图结果迟到，角色已切换时不串写', (tester) async {
    late Uint8List png;
    await tester.runAsync(() async {
      png = await _png(64, 48, 0x7a6fb1);
    });
    final path = '${dir.path}/late.png';
    File(path).writeAsBytesSync(png);
    pickResult = [path];
    pickGate = Completer<void>();
    await setupPersonas(tester);
    final oldPause = dataMaintenance.pause;
    final oldResume = dataMaintenance.resume;
    final oldClose = dataMaintenance.closeTransport;
    addTearDown(() {
      dataMaintenance
        ..pause = oldPause
        ..closeTransport = oldClose
        ..resume = oldResume;
    });
    dataMaintenance
      ..pause = () async {}
      ..closeTransport = () async {}
      ..resume = () async {};
    await start(tester);
    await openEditor(tester);
    await tester.tap(find.text('选封面'));
    await tester.pump();
    expect(find.text('正在读取图片…'), findsOneWidget);
    final switching = androidPersonaSwitch.select(
      personaClient.packs.firstWhere((p) => p.id == 'second'),
    );
    await tester.pump();
    expect(find.text('角色已变更，请重新打开。'), findsOneWidget);
    pickGate!.complete();
    await drain(tester);
    await tester.pumpAndSettle();
    // 编辑器已作废：迟到结果被丢弃，双方都不串写。
    expect(find.text('已选封面'), findsNothing);
    expect(find.text('角色已变更，请重新打开。'), findsOneWidget);
    await tester.runAsync(() => switching);
    expect(readPrefs(), isNot(contains('persona.appearance.')));
    expect(Directory('$preferencesDirectory/appearance').existsSync(), isFalse);
    expect(tester.takeException(), isNull);
  }, variant: android);
}
