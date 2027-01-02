import 'dart:convert';
import 'dart:io';

import '../chat_history.dart';
import '../chat_history_io.dart';
import 'desktop_records_io.dart';

/// 续聊位置和气泡历史用同一个角色 ID。主动消息仍读取当前连接的指针。
class DesktopSession {
  DesktopSession(String home)
    : pointer = File('$home/desktop-session'),
      _owner = null;

  DesktopSession._scoped(String directory, String id)
    : pointer = File('$directory/role-$id/current.txt'),
      _owner = id;

  final File pointer;
  final String? _owner;
  bool get _legacy => _owner == null;
  Directory get _directory => pointer.parent.parent;
  File get _owners => File('${_directory.path}/owners.json');
  String get historyPath => '${pointer.parent.path}/history.jsonl';

  static Directory directoryFor(String home, String dataRoot) {
    final standard =
        Directory('$dataRoot/dsh').absolute.uri == Directory(home).absolute.uri;
    return Directory(standard ? '$dataRoot/sessions/desktop' : '$home/desktop');
  }

  /// 1.0.4 没有标注每条历史的角色。只在首次创建角色目录时认领一次，
  /// 保留旧文件。之后没有指针就开新会话，绝不捞别人的最近会话。
  static DesktopSession forPersona({
    required String home,
    required String workspace,
    required String personaId,
    required String dataRoot,
    String? legacyOwner,
  }) {
    final valid = RegExp(r'^[a-z][a-z0-9_-]{1,63}$');
    if (!valid.hasMatch(personaId) ||
        !valid.hasMatch(legacyOwner ?? personaId)) {
      throw const FormatException('人设 ID 无效，无法安全恢复会话。');
    }
    // 内核会检查 dsh/sessions 下所有 JSONL。界面历史另存到原有的
    // 备份树 sessions/desktop，自定义 DSH_HOME 同样使用独立目录。
    final directory = directoryFor(home, dataRoot);
    final root = directory.parent;
    final session = DesktopSession._scoped(directory.path, personaId);
    for (final folder in [root, directory, session.pointer.parent]) {
      if (FileSystemEntity.isLinkSync(folder.path)) {
        throw const FileSystemException('会话目录不能是符号链接。');
      }
    }
    if (!directory.existsSync()) {
      root.createSync(recursive: true);
      final staging = root.createTempSync('.desktop-');
      try {
        final target = DesktopSession._scoped(
          staging.path,
          legacyOwner ?? personaId,
        );
        final old = DesktopSession(home);
        // 清空数据会移走 sessions，不能再从遗留的旧指针恢复已清空的对话。
        if (Directory('$home/sessions').existsSync()) {
          final previous = old.saved(workspace);
          if (previous != null) target.select(previous);
          final file = File('$dataRoot/chat/history.jsonl');
          if (FileSystemEntity.typeSync(file.path, followLinks: false) ==
              FileSystemEntityType.file) {
            target.pointer.parent.createSync(recursive: true);
            file.copySync(target.historyPath);
            // 编号旁挂跟着正文一起搬：只搬正文会让旧角色首轮就丢掉编号。
            final sidecar = File(chatHistoryLinkPath(file.path));
            if (FileSystemEntity.typeSync(sidecar.path, followLinks: false) ==
                FileSystemEntityType.file) {
              sidecar.copySync(chatHistoryLinkPath(target.historyPath));
            }
          }
        }
        staging.renameSync(directory.path);
      } finally {
        if (staging.existsSync()) staging.deleteSync(recursive: true);
      }
    }
    for (final path in [
      session.pointer.path,
      session.historyPath,
      session._owners.path,
      '${session.pointer.path}.inbox',
    ]) {
      if (FileSystemEntity.isLinkSync(path)) {
        throw const FileSystemException('会话记录不能是符号链接。');
      }
    }
    // 主动联系插件在内核握手前就需要写入自己的 inbox 定位文件。
    session.pointer.parent.createSync(recursive: true);
    return session;
  }

  static final _legacyId = RegExp(r'^ondra-(\d+)-\d+$');

  Map<String, String> _readOwners() {
    final file = _owners;
    if (FileSystemEntity.isLinkSync(file.path)) {
      throw const FileSystemException('会话归属表不能是符号链接。');
    }
    if (!file.existsSync()) return {};
    return Map<String, String>.from(jsonDecode(file.readAsStringSync()) as Map);
  }

  Set<String> ownedSessions() => {
    for (final entry in _readOwners().entries)
      if (entry.value == _owner && _legacyId.hasMatch(entry.key)) entry.key,
  };

  void _claim(String id) {
    final owners = _readOwners();
    final existing = owners[id];
    if (existing == _owner) return;
    if (existing != null) throw StateError('该会话已属于其他角色。');
    // Older per-role installations only kept current.txt. Never let a
    // copied pointer race the actual owner during the first upgrade.
    for (final folder
        in _directory.listSync(followLinks: false).whereType<Directory>()) {
      final name = folder.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (!name.startsWith('role-') || name == 'role-$_owner') continue;
      final other = File('${folder.path}/current.txt');
      if (FileSystemEntity.typeSync(other.path, followLinks: false) ==
              FileSystemEntityType.file &&
          other.readAsStringSync().trim() == id) {
        throw StateError('多个角色指向同一会话，已暂停恢复。');
      }
    }
    owners[id] = _owner!;
    writeDesktopRecord(_owners, jsonEncode(owners));
  }

  String? saved(String workspace) {
    if (FileSystemEntity.isLinkSync(pointer.path)) {
      throw const FileSystemException('会话指针不能是符号链接。');
    }
    if (pointer.existsSync()) {
      final id = pointer.readAsStringSync().trim();
      if (_legacyId.hasMatch(id)) {
        if (!_legacy) withDesktopLock(_directory, () => _claim(id));
        return id;
      }
      if (!_legacy) throw StateError('会话指针损坏，已暂停恢复。');
    }
    if (!_legacy || !Directory(workspace).existsSync()) return null;
    // v1.0.2 created timestamped sessions but never saved the last desktop id.
    // DSH groups session directories by the canonical working directory.
    final cwd = Directory(workspace).resolveSymbolicLinksSync();
    final readable = cwd
        .replaceAll(RegExp(r'[/\\:]+'), '-')
        .codeUnits
        .map((unit) {
          final ch = String.fromCharCode(unit);
          return RegExp(r'^[A-Za-z0-9._-]$').hasMatch(ch)
              ? ch
              : '~${unit.toRadixString(16).toUpperCase().padLeft(4, '0')}';
        })
        .join()
        .replaceFirst(RegExp(r'^-+'), '');
    final name = readable.isEmpty ? 'root' : readable;
    final project = Directory(
      '${pointer.parent.path}/sessions/--${name.length > 251 ? name.substring(0, 251) : name}--',
    );
    if (!project.existsSync()) return null;
    String? latest;
    var stamp = -1;
    for (final entity
        in project.listSync(followLinks: false).whereType<Directory>()) {
      final id = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
      final match = _legacyId.firstMatch(id);
      if (match == null) continue;
      final at = int.tryParse(match[1]!) ?? -1;
      if (at > stamp &&
          entity
              .listSync(followLinks: false)
              .whereType<File>()
              .any(
                (f) =>
                    RegExp(r'^session(?:\.v\d+)?\.jsonl(?:\.zstd)?$')
                        .hasMatch(f.uri.pathSegments.last),
              )) {
        stamp = at;
        latest = id;
      }
    }
    return latest;
  }

  void select(String id) {
    if (!_legacyId.hasMatch(id)) throw const FormatException('会话编号无效。');
    pointer.parent.createSync(recursive: true);
    if (_legacy) return writeDesktopRecord(pointer, id);
    withDesktopLock(_directory, () {
      _claim(id);
      writeDesktopRecord(pointer, id);
    });
  }

  Iterable<ChatHistoryRecord> replay(String id, {String? ledger}) sync* {
    final locator = File('${pointer.path}.inbox');
    if (FileSystemEntity.typeSync(locator.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return;
    }
    final file = File(locator.readAsStringSync().trim());
    if (ledger != null && File(ledger).absolute.uri != file.absolute.uri) {
      return;
    }
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return;
    }
    final contents = file.readAsStringSync();
    if (contents.trim().isEmpty) return;
    final state = jsonDecode(contents);
    if (state is! Map || state['outbox'] is! List) return;
    for (final entry in state['outbox'] as List) {
      if (entry is! Map ||
          entry['conversationId'] != id ||
          entry['desktopSegments'] is! List) {
        continue;
      }
      final record = delivery(entry, entry['desktopSegments']);
      if (record != null) yield record;
    }
  }

  static ChatHistoryRecord? delivery(Map data, Object? parts) {
    final id = data['id'];
    final text = data['text'];
    final at = data['at'];
    final sessionId = data['conversationId'];
    if (id is! String ||
        id.isEmpty ||
        sessionId is! String ||
        sessionId.isEmpty ||
        text is! String ||
        text.trim().isEmpty ||
        at is! int) {
      return null;
    }
    final segments = parts is List
        ? parts.whereType<String>().where((s) => s.isNotEmpty).toList()
        : null;
    return ChatHistoryRecord(
      role: 'assistant',
      text: text,
      at: at,
      deliveryId: id,
      sessionId: sessionId,
      segments: segments == null || segments.isEmpty ? [text] : segments,
    );
  }
}
