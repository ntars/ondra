import 'dart:typed_data';
import 'dart:ui' as ui;

/// Web 兜底：没有可写文件系统，头像固定用默认图。
///
/// 之所以不是「内存里存一份」：Web 预览每次刷新都回到默认图，那种「换了头像
/// 但刷新就没了」的假能力比明说不支持更糟。真正要做，应该走 localStorage +
/// 浏览器文件选择，那是另一件事，这里不假装。
bool get avatarPickerSupported => false;

bool get requiresAvatarRole => false;

Uint8List? readAvatarBytes([String? directory]) => null;

Future<ui.Image?> Function()? get avatarImagePicker => null;

Future<bool> pickAvatar([String? directory]) async => false;

void writeAvatar(String directory, Uint8List bytes) =>
    throw UnsupportedError('Avatar storage is unavailable on web');

void clearAvatar([String? directory]) {}
