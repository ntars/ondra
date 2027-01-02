import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/appearance_pick.dart';

/// 用虚构数据验证「选一张图并读回 PNG」的真实解码链路。
///
/// 走真实 `dart:ui` 解码，才能暴露 buffer 归属缺陷：此前实现调用
/// `ui.instantiateImageCodecWithSize`（它会在自己的 `finally` 里释放 buffer），
/// 又在外面 `finally { buffer.dispose(); }` 二次释放，命中 `ImmutableBuffer` 断言。
/// 修复后 `buffer` 由本函数自持自放，成功与失败都只释放一次自有资源。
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

Future<(int, int)> _size(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      return (descriptor.width, descriptor.height);
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<Uint8List> _write(Directory dir, String name, List<int> bytes) async {
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes);
  return bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
}

const _channel = MethodChannel('ondra/documents');

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ondra-appearance-pick-');
  });

  tearDown(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, null);
    dir.deleteSync(recursive: true);
  });

  void mockPick(Object? result) {
    final messenger = TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method != 'pick') return null;
      return result;
    });
  }

  testWidgets('有效 PNG 解码成功，重复选图不再二次释放', (tester) async {
    await tester.runAsync(() async {
      await _write(dir, 'cover.png', await _png(96, 64, 0x8dae72));
      mockPick([File('${dir.path}/cover.png').path]);
      // 缺陷版本会在这里抛断言（buffer 二次释放）并返回 null。
      final first = await pickAppearanceImage();
      expect(first, isNotNull, reason: '有效图片必须解码成功');
      expect(first!.length, greaterThan(24));
      expect(
        first.sublist(0, 8),
        orderedEquals([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
      );
      final (width, height) = await _size(first);
      expect((width, height), (96, 64));
      // 连续两次选同一张图：每次自有 buffer 各释放一次，不应命中断言。
      final second = await pickAppearanceImage();
      expect(second, first);
    });
  });

  testWidgets('超过上限的宽图按宽边等比缩到 2048', (tester) async {
    await tester.runAsync(() async {
      await _write(dir, 'wide.png', await _png(2600, 1300, 0x7a6fb1));
      mockPick([File('${dir.path}/wide.png').path]);
      final out = await pickAppearanceImage();
      expect(out, isNotNull);
      final (width, height) = await _size(out!);
      expect(width, 2048);
      expect(height, 1024);
    });
  });

  testWidgets('超过上限的高图按高边等比缩到 2048', (tester) async {
    await tester.runAsync(() async {
      await _write(dir, 'tall.png', await _png(1200, 2600, 0x8dae72));
      mockPick([File('${dir.path}/tall.png').path]);
      final out = await pickAppearanceImage();
      expect(out, isNotNull);
      final (width, height) = await _size(out!);
      expect(height, 2048);
      expect(width, 945);
    });
  });

  testWidgets('取消选图返回 null 且不产出文件，不改动原文件', (tester) async {
    await tester.runAsync(() async {
      final source = await _write(
        dir,
        'origin.png',
        await _png(48, 48, 0x8dae72),
      );
      mockPick(const <String>[]);
      expect(await pickAppearanceImage(), isNull);
      // 通道未返回路径：私有目录保持不变，原文件也不被读改。
      expect(
        Directory(
          dir.path,
        ).listSync().whereType<File>().map((f) => f.uri.pathSegments.last),
        ['origin.png'],
      );
      expect(File('${dir.path}/origin.png').readAsBytesSync(), source);
    });
  });

  testWidgets('通道不可用（无插件）不生成文件', (tester) async {
    await tester.runAsync(() async {
      mockPick(null);
      expect(await pickAppearanceImage(), isNull);
      expect(Directory(dir.path).listSync(), isEmpty);
    });
  });

  testWidgets('路径失效返回 null，不吞解码异常', (tester) async {
    await tester.runAsync(() async {
      mockPick([File('${dir.path}/missing.png').path]);
      expect(await pickAppearanceImage(), isNull);

      // 坏图：字节存在但不是可解码图片，必须抛出而不是静默返回 null。
      final bad = File('${dir.path}/bad.png');
      await bad.writeAsBytes([0x89, 0x50, 0x4e, 0x47, 0, 0, 0, 0]);
      mockPick([bad.path]);
      await expectLater(pickAppearanceImage(), throwsA(anything));
    });
  });
}
