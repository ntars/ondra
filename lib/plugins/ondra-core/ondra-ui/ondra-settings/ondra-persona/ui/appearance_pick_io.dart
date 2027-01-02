import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ondra/app/android_native.dart';
import 'package:ondra/app/desktop_picker.dart';
import 'package:ondra/app/platform_capabilities.dart';

/// 选一张图并读回 PNG 字节（外观封面 / 聊天背景）。
///
/// 只选一张、只读回字节：不落盘、不裁切，交给外观存储在确认写入时做指纹与
/// 尺寸校验。用户取消或通道不可用返回 null；图片无法解码时抛出异常，由调用方
/// 处理提示，这里不吞异常。
/// 系统选择器给的是缓存副本或用户原文件，这里只读不改（不清缓存、不动原件）。
///
/// 资源归属：`ImageDescriptor` 不接管 `buffer`，所以 `buffer` 由本函数在
/// `finally` 中释放；`descriptor`、`codec`、`image` 同为自有资源，各自就近释放。
/// 不调用 `ui.instantiateImageCodecWithSize`：那个入口会在自己的 `finally` 里
/// 释放 `buffer`，本函数再释放一次会命中 `ImmutableBuffer` 的断言。
Future<Uint8List?> pickAppearanceImage() async {
  final List<String> picked;
  if (ondraCapabilities.androidDocuments) {
    picked = await pickAndroidImages(1);
  } else if (ondraCapabilities.filePicker) {
    picked = await DesktopPicker.pickFiles(prompt: '选择一张图片', limit: 1);
  } else {
    return null;
  }
  if (picked.isEmpty) return null;
  final file = File(picked.single);
  if (!file.existsSync()) return null;
  final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      // 只在超过上限时给出目标尺寸，保持原图方向上的等比缩放语义。
      final int? targetWidth =
          descriptor.width > 2048 && descriptor.width >= descriptor.height
          ? 2048
          : null;
      final int? targetHeight = targetWidth == null && descriptor.height > 2048
          ? 2048
          : null;
      final codec = await descriptor.instantiateCodec(
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final data = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (data == null) return null;
          return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}
