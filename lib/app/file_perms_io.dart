/// 文件权限收紧：`644 → 600`。
///
/// ## 为什么这件事必须在写入侧做，而不是靠 umask
///
/// `mkdirSync({mode})` **只对新建目录生效**。已存在的目录不会被改，
/// 新建的文件则完全走 `umask`——默认 022 就是 `644`，同机其它用户可读。
///
/// 已经在 `~/.ondra/` 下实测到 13 个 `644` 文件：`models.json`（含 API key）、
/// `prefs.json`、`browser-sites.json`、以及 `logs/` 下五份日志。
/// 日志里是对话正文，`models.json` 里是密钥——这两类的可读范围不该跟 umask 走。
///
/// ## 为什么不用 `File.create(mode:)`
///
/// Dart 的 `File` 没有 `mode` 参数。安卓直接调用系统 libc，避免每次
/// 写偏好、保存密钥或恢复文件都要在界面线程启动一个外部进程。
///
/// ## 失败时怎么办
///
/// **不抛。** 权限收紧失败（Windows 无 `chmod`、只读卷、容器里没那个二进制）
/// 不该让一次正常的配置保存失败——那会把「安全性没做到」升级成「功能不可用」。
/// 但也不能静默：调用方拿 `bool` 决定要不要记日志。
///
/// Windows 上直接返回 `true`：NTFS 的 ACL 默认就是用户私有，
/// 没有 `644` 这个概念，这里的「失败」没有实际含义。
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

final _androidChmod = DynamicLibrary.open('libc.so')
    .lookupFunction<
      Int32 Function(Pointer<Utf8>, Uint32),
      int Function(Pointer<Utf8>, int)
    >('chmod');

bool _tighten(FileSystemEntity entity, int mode) {
  if (Platform.isWindows) return true;
  try {
    if (!entity.existsSync()) return false;
    if (Platform.isAndroid) {
      final path = entity.path.toNativeUtf8();
      try {
        return _androidChmod(path, mode) == 0;
      } finally {
        malloc.free(path);
      }
    }
    final args = [mode.toRadixString(8), entity.path];
    return Process.runSync('chmod', args).exitCode == 0;
  } on ProcessException {
    return false;
  } on FileSystemException {
    return false;
  } on ArgumentError {
    return false;
  }
}

/// 把 [file] 的权限收紧到 `600`（仅属主可读写）。
///
/// 返回是否成功。文件不存在时返回 `false`——没有东西可收紧。
bool tightenFilePermissions(File file) => _tighten(file, 0x180);

/// 把 [dir] 的权限收紧到 `700`（仅属主可进入）。
bool tightenDirPermissions(Directory dir) => _tighten(dir, 0x1c0);

/// 先在同卷的私有目录中完整写入再替换，避免保存中断时截断凭据或连接清单。
void replacePrivateText(File file, String text) {
  if (FileSystemEntity.isLinkSync(file.path)) {
    throw const FileSystemException('私有配置不能是符号链接');
  }
  file.parent.createSync(recursive: true);
  final stage = file.parent.createTempSync('.ondra-write-');
  try {
    if (!tightenDirPermissions(stage)) {
      throw const FileSystemException('不能保护临时目录');
    }
    final next = File('${stage.path}/next')..createSync(exclusive: true);
    if (!tightenFilePermissions(next)) {
      throw const FileSystemException('不能保护私有配置');
    }
    next.writeAsStringSync(text, flush: true);
    next.renameSync(file.path);
  } finally {
    try {
      stage.deleteSync(recursive: true);
    } on FileSystemException {
      // 文件已替换时，临时目录的清理错误不能被当作提交失败。
    }
  }
}
