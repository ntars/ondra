import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/app/home_dir.dart';
import 'package:ondra/app/avatar.dart';
import 'package:ondra/app/avatar_io.dart';
import 'package:ondra/design/theme.dart';

/// 可切换身份的角色来源，用来验证「取景期间切换角色」的迟到回调保护。
class _RoleSource extends ChangeNotifier {
  String id = 'role-a';

  void switchTo(String next) {
    id = next;
    notifyListeners();
  }
}

void main() {
  test('角色头像独立读取和重置，切换到无头像的角色不会保留旧图', () async {
    final home = await Directory.systemTemp.createTemp('avatar-roles-');
    final a = home.path;
    final b = Directory('$a/role-b')..createSync();
    final store = AvatarStore();
    addTearDown(() async {
      store.dispose();
      await home.delete(recursive: true);
    });
    final original = File(avatarTargetPath(a))..writeAsBytesSync([1, 2]);
    store.bindDesktop(a);
    expect(store.bytes, [1, 2]);
    store.bindDesktop(b.path);
    expect(store.bytes, isNull);
    File(avatarTargetPath(b.path)).writeAsBytesSync([3, 4]);
    store.reload();
    expect(store.bytes, [3, 4]);
    store.reset();
    expect(store.bytes, isNull);
    expect(original.readAsBytesSync(), [1, 2]);
    store.bindDesktop(a);
    expect(store.bytes, [1, 2]);
    store.bindDesktop(null);
    expect(store.bytes, isNull);
  });

  test('头像路径与读取端共用数据根目录', () {
    expect(avatarTargetPath(), '$ondraUserDataRoot/avatar.png');
    expect(
      avatarTargetPath('/tmp/ondra-test'),
      '/tmp/ondra-test/avatar.png',
    );
  });

  test('只接受 System.Drawing 能直接解码的常见格式', () {
    for (final path in [
      r'C:\Users\a\photo.PNG',
      '/tmp/a.jpeg',
      '/tmp/a.bmp',
      '/tmp/a.tif',
    ]) {
      expect(avatarSourceSupported(path), isTrue, reason: path);
    }
    for (final path in ['/tmp/a.heic', '/tmp/a.webp', '/tmp/a.txt', '/tmp/a']) {
      expect(avatarSourceSupported(path), isFalse, reason: path);
    }
  });

  test('PowerShell 脚本转义路径并把裁切尺寸写死为 512', () {
    final script = buildWindowsAvatarScript(
      r"C:\Users\O'Brien\photo.jpg",
      r"C:\Users\O'Brien\.ondra\avatar.png",
    );
    expect(script, contains(r"'C:\Users\O''Brien\photo.jpg'"));
    expect(script, contains('System.Drawing.Bitmap(512, 512)'));
    expect(script, contains('ImageFormat]::Png'));
    expect(script, contains('Move-Item -LiteralPath'));
  });

  test('转换成功、失败与取消形状一致', () async {
    final previous = debugAvatarProcessRunner;
    addTearDown(() => debugAvatarProcessRunner = previous);
    debugAvatarProcessRunner = (cmd, args, {stdoutEncoding, stderrEncoding}) async {
      expect(cmd, 'powershell');
      expect(args, contains('-STA'));
      return ProcessResult(0, 0, 'ok\n', '');
    };
    expect(await convertWindowsAvatar('/tmp/a.png', target: '/tmp/out.png'), isTrue);

    debugAvatarProcessRunner = (cmd, args, {stdoutEncoding, stderrEncoding}) async {
      return ProcessResult(0, 1, '', 'bad image');
    };
    expect(await convertWindowsAvatar('/tmp/a.png', target: '/tmp/out.png'), isFalse);

    // 不合法的扩展名甚至不应该起 PowerShell。
    var started = false;
    debugAvatarProcessRunner = (cmd, args, {stdoutEncoding, stderrEncoding}) async {
      started = true;
      return ProcessResult(0, 0, 'ok', '');
    };
    expect(await convertWindowsAvatar('/tmp/a.heic', target: '/tmp/out.png'), isFalse);
    expect(started, isFalse);
  });

  testWidgets('安卓收到非方形原图先取景，取消不写入，通道失败可重试', (t) async {
    final home = Directory.systemTemp.createTempSync('avatar-android-');
    final store = AvatarStore()..bindDesktop(home.path);
    addTearDown(() {
      store.dispose();
      home.deleteSync(recursive: true);
    });
    final png = await t.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xff036248), BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(480, 240);
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data!.buffer.asUint8List();
    });
    var count = 0;
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('ondra/avatar'), (
      call,
    ) async {
      expect(call.method, 'pickImage');
      if (++count == 1) throw PlatformException(code: 'avatar');
      return png;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('ondra/avatar'),
        null,
      ),
    );
    await t.pumpWidget(
      MaterialApp(theme: ondraTheme(Brightness.dark), home: const Scaffold()),
    );
    final context = t.element(find.byType(Scaffold));
    expect(await store.pick(context), isFalse);
    await t.pumpAndSettle();
    expect(find.text('图片无法打开，请换一张图片。'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    final picking = store.pick(context);
    final frame = find.byKey(const ValueKey('avatar-viewfinder'));
    for (var i = 0; i < 100 && frame.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(frame.hitTestable(), findsOneWidget);
    await t.drag(frame, const Offset(-80, 0));
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(await picking, isFalse);
    expect(store.bytes, isNull);
    expect(count, 2);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('安卓默认居中可拖动，确认后才写入 512 方图', (t) async {
    final home = Directory.systemTemp.createTempSync('avatar-android-save-');
    final store = AvatarStore()..bindDesktop(home.path);
    addTearDown(() {
      store.dispose();
      home.deleteSync(recursive: true);
    });
    final png = await t.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xff036248), BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(480, 240);
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data!.buffer.asUint8List();
    });
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('ondra/avatar'),
      (call) async => png,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('ondra/avatar'),
        null,
      ),
    );
    await t.pumpWidget(
      MaterialApp(theme: ondraTheme(Brightness.dark), home: const Scaffold()),
    );
    final context = t.element(find.byType(Scaffold));
    expect(store.bytes, isNull);
    var finished = false;
    var ok = false;
    store.pick(context).then((value) {
      finished = true;
      ok = value;
    });
    final frame = find.byKey(const ValueKey('avatar-viewfinder'));
    for (var i = 0; i < 200 && frame.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(frame.hitTestable(), findsOneWidget);
    // 确认前可调整：拖动取景区后确认仍然生效。
    await t.drag(frame, const Offset(-120, 40));
    await t.pumpAndSettle();
    // 确认之前不写盘。
    expect(store.bytes, isNull);
    await t.tap(find.text('确定'));
    for (var i = 0; i < 200 && !finished; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(finished, isTrue);
    expect(ok, isTrue);
    final saved = store.bytes;
    expect(saved, isNotNull);
    // PNG 落盘，且是 512 方图。
    expect(saved!.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
    final size = await t.runAsync(() async {
      final codec = await ui.instantiateImageCodec(saved);
      final decoded = await codec.getNextFrame();
      final value = (decoded.image.width, decoded.image.height);
      decoded.image.dispose();
      codec.dispose();
      return value;
    });
    expect(size, (512, 512));
    expect(File(avatarTargetPath(home.path)).existsSync(), isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('安卓取景期间切换角色，确认后也不写入', (t) async {
    final home = Directory.systemTemp.createTempSync('avatar-android-role-');
    final roles = _RoleSource();
    final store = AvatarStore()
      ..bindDesktop(home.path)
      ..roleBinding = AvatarRoleBinding(
        identity: () => roles.id,
        listenable: roles,
      );
    addTearDown(() {
      store.dispose();
      roles.dispose();
      home.deleteSync(recursive: true);
    });
    final png = await t.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xff036248), BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(480, 240);
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data!.buffer.asUint8List();
    });
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('ondra/avatar'),
      (call) async => png,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('ondra/avatar'),
        null,
      ),
    );
    await t.pumpWidget(
      MaterialApp(theme: ondraTheme(Brightness.dark), home: const Scaffold()),
    );
    final context = t.element(find.byType(Scaffold));
    var finished = false;
    var ok = true;
    store.pick(context).then((value) {
      finished = true;
      ok = value;
    });
    final frame = find.byKey(const ValueKey('avatar-viewfinder'));
    for (var i = 0; i < 200 && frame.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(frame.hitTestable(), findsOneWidget);
    // 取景还没确认时切换角色：这一份取景结果必须作废，不落盘。
    roles.switchTo('role-b');
    await t.pumpAndSettle();
    await t.tap(find.text('确定'));
    for (var i = 0; i < 200 && !finished; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(finished, isTrue);
    expect(ok, isFalse);
    expect(store.bytes, isNull);
    expect(File(avatarTargetPath(home.path)).existsSync(), isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
