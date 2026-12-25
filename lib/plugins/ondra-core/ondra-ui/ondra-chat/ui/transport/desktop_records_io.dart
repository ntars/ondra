import 'dart:io';

/// All desktop clients share just one metadata directory. Hold the OS lock
/// across read/modify/rename, so even two app instances cannot both adopt a
/// legacy profile or a session id. A crashed writer leaves no empty marker.
T withDesktopLock<T>(Directory directory, T Function() action) {
  final lock = File('${directory.path}/.desktop.lock');
  if (FileSystemEntity.isLinkSync(lock.path)) {
    throw const FileSystemException('会话锁不能是符号链接。');
  }
  final handle = lock.openSync(mode: FileMode.append);
  try {
    handle.lockSync(FileLock.exclusive);
    return action();
  } finally {
    handle.closeSync();
  }
}

void writeDesktopRecord(File file, String text) {
  if (FileSystemEntity.isLinkSync(file.path)) {
    throw const FileSystemException('会话记录不能是符号链接。');
  }
  final tmp = File(
    '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
  );
  tmp.createSync(exclusive: true);
  try {
    tmp.writeAsStringSync(text, flush: true);
    tmp.renameSync(file.path);
  } finally {
    if (tmp.existsSync()) tmp.deleteSync();
  }
}
