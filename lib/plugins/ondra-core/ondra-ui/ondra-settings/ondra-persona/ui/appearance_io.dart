import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:ondra/app/file_perms_io.dart';
import 'package:ondra/app/prefs_io.dart';
import 'package:ondra/design/form_factor.dart';

import '../../../contracts/persona_model.dart';
import 'appearance_data.dart';

final _digest = RegExp(r'^[a-f0-9]{64}$');
const _limit = 17 * 1024 * 1024;

String _role(String id) => sha256.convert(utf8.encode(id)).toString();
String _toneKey(String id) => 'persona.cardTone.$id';
String _key(String id) => 'persona.appearance.$id';

FileSystemEntityType _type(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false);

bool _directory(String path) {
  final type = _type(path);
  if (type == FileSystemEntityType.notFound) return false;
  if (type != FileSystemEntityType.directory) {
    throw const FileSystemException('外观存储位置无效');
  }
  return true;
}

// 真实 Android 的 /data/user/0 是系统到 /data/data 的别名；path_provider
// 返回 /data/user/0/<包名>/app_flutter，规范化后会落到 /data/data 下。
// 只放行这一对精确的系统别名，其他祖先链接、同名冒充和重定向一律拒绝。
const _androidAliasPairs = <(String, String)>[
  ('/data/user/0', '/data/data'),
  ('/data/data', '/data/user/0'),
];

/// 宿主测试无法创建 /data/user/0，可把同一套别名核验指向临时联接点。
/// 仅非 Android 宿主读取；生产 Android 始终只认上面的系统路径。
String? debugAppearanceAliasLink;
String? debugAppearanceAliasTarget;

List<(String, String)> get _trustedAliases {
  if (Platform.isAndroid) return _androidAliasPairs;
  final link = debugAppearanceAliasLink;
  final target = debugAppearanceAliasTarget;
  if (link == null || target == null || link.isEmpty || target.isEmpty) {
    return const [];
  }
  return [(link, target)];
}

String _pathKey(String path) {
  final uri = Directory(path).absolute.uri.normalizePath().toString();
  return Platform.isWindows ? uri.toLowerCase() : uri;
}

String _uriKey(Uri uri) {
  final value = uri.normalizePath().toString();
  return Platform.isWindows ? value.toLowerCase() : value;
}

bool _samePath(String a, String b) => _pathKey(a) == _pathKey(b);

String? _resolveLinkTarget(String linkPath, String raw) {
  if (raw.isEmpty) return null;
  if (Directory(raw).isAbsolute) return raw;
  try {
    return Directory(linkPath).parent.uri.resolve(raw).toFilePath();
  } catch (_) {
    return null;
  }
}

Uri? _aliasCanonical(String confirmed, String linkPath, String targetPath) {
  final confirmedUri = Directory(confirmed).absolute.uri.normalizePath();
  final linkUri = Directory(linkPath).absolute.uri.normalizePath();
  if (!confirmedUri.path.startsWith(linkUri.path)) return null;
  final rest = confirmedUri.path.substring(linkUri.path.length);
  final targetUri = Directory(targetPath).absolute.uri.normalizePath();
  return targetUri.resolve(rest);
}

/// 核验一对候选别名是不是真实同一目录：链接必须是真实目录链接，
/// readlink 目标与解析结果都要落在对端，不能只凭字符串相等放行。
bool verifiedAliasLink(String linkPath, String targetPath) {
  // 对端必须是真实目录而不是再一层链接，避免同名冒充。
  if (_type(targetPath) != FileSystemEntityType.directory) return false;
  if (_type(linkPath) != FileSystemEntityType.link) return false;
  String raw;
  try {
    raw = Link(linkPath).targetSync();
  } catch (_) {
    return false;
  }
  final resolvedTarget = _resolveLinkTarget(linkPath, raw);
  if (resolvedTarget == null || !_samePath(resolvedTarget, targetPath)) {
    return false;
  }
  String resolvedLink;
  try {
    resolvedLink = Directory(linkPath).resolveSymbolicLinksSync();
  } catch (_) {
    return false;
  }
  return _samePath(resolvedLink, targetPath);
}

// 不接受 TMPDIR 回落、同名冒充的 app_flutter 或祖先路径中的链接。
// 系统交付的私有目录（confirmed）本身必须存在且是普通目录；它上面的系统
// 祖先查询被拒（notFound）属父层信息缺失，不再据此判死。
// 测试只使用 setPrefHome 重定向的目录，生产必须与 path_provider 一致。
void _checkRoot(String root) {
  final confirmed = confirmedPreferenceHome;
  if (!ondraIsAndroid ||
      confirmed == null ||
      confirmed.isEmpty ||
      !Directory(confirmed).isAbsolute ||
      (Platform.isAndroid && !confirmed.endsWith('/app_flutter')) ||
      Directory(root).absolute.uri !=
          Directory('$confirmed/.ondra').absolute.uri) {
    throw const FileSystemException('无法确认外观资料的私有目录');
  }
  final docs = Directory(confirmed);
  final ancestors = <String>[];
  for (var d = docs; d.parent.path != d.path; d = d.parent) {
    ancestors.add(d.path);
  }
  final aliases = _trustedAliases;
  Uri? canonical;
  for (final path in ancestors.reversed) {
    final type = _type(path);
    if (type == FileSystemEntityType.directory) continue;
    if (type == FileSystemEntityType.notFound) {
      // 系统交付的私有目录本身必须存在（叶子不可达才判死）。位于它上面的
      // 系统祖先（/data、/data/user 等）在真机沙箱里可能不可枚举或查询被拒，
      // 这是父层信息缺失，不代表这块叶子目录不属于本应用：不能仅凭
      // 「祖先查不到」就把仍可读写的私有目录判死。改向/冒充由下面的链接
      // 校验与最终 resolveSymbolicLinksSync 比对继续兜底。
      if (_samePath(path, confirmed)) {
        throw const FileSystemException('私有目录不可用');
      }
      continue;
    }
    if (type == FileSystemEntityType.link && canonical == null) {
      for (final (linkPath, targetPath) in aliases) {
        if (!_samePath(path, linkPath)) continue;
        if (!verifiedAliasLink(linkPath, targetPath)) break;
        final next = _aliasCanonical(confirmed, linkPath, targetPath);
        if (next == null) break;
        canonical = next;
        break;
      }
      if (canonical != null) continue;
    }
    throw const FileSystemException('私有目录不可用');
  }
  final expected = canonical ?? Directory(confirmed).absolute.uri;
  final String resolved;
  try {
    resolved = docs.resolveSymbolicLinksSync();
  } catch (_) {
    throw const FileSystemException('私有目录不可用');
  }
  if (_uriKey(Directory(resolved).absolute.uri) != _uriKey(expected)) {
    throw const FileSystemException('私有目录不能重定向');
  }
  _directory(root);
}

Map<String, dynamic> _read(String root) {
  _checkRoot(root);
  if (!_directory(root)) return {};
  final file = File('$root/prefs.json');
  final type = _type(file.path);
  if (type == FileSystemEntityType.notFound) return {};
  if (type != FileSystemEntityType.file) throw const FileSystemException();
  final raw = jsonDecode(file.readAsStringSync());
  if (raw is! Map<String, dynamic> ||
      raw.values.any((v) => v is! String && v is! num && v is! bool)) {
    throw const FormatException();
  }
  return raw;
}

RoleAppearance _parse(String root, String id, Map<String, dynamic> all) {
  final tone = all[_toneKey(id)]?.toString();
  final value = all[_key(id)] as String?;
  final data = value == null
      ? <String, dynamic>{}
      : jsonDecode(value) as Map<String, dynamic>;
  if (data.keys.any((k) => !const {'chatTone', 'cover', 'chat'}.contains(k))) {
    throw const FormatException();
  }
  AppearanceLayer layer(int? index, String? ref) {
    if ((index != null && (index < 0 || index >= cardTones.length)) ||
        (ref != null && !_digest.hasMatch(ref))) {
      throw const FormatException();
    }
    return AppearanceLayer(tone: index, ref: ref);
  }

  return RoleAppearance(
    version: (root, id, tone, value),
    card: layer(
      tone == null ? null : int.parse(tone),
      data['cover'] as String?,
    ),
    chat: layer(data['chatTone'] as int?, data['chat'] as String?),
  );
}

RoleAppearance settings(String id) {
  try {
    final root = preferencesDirectory;
    if (!isValidPersonaId(id) || id == OndraPersona.unknown.id) {
      throw const FormatException();
    }
    return _parse(root, id, _read(root));
  } catch (_) {
    return const RoleAppearance(invalid: true);
  }
}

Directory _folder(String root, String role, {bool create = false}) {
  _checkRoot(root);
  for (final path in [root, '$root/appearance', '$root/appearance/$role']) {
    if (!_directory(path)) {
      if (!create) throw const FileSystemException();
      Directory(path).createSync();
    }
  }
  return Directory('$root/appearance/$role');
}

// 摘要同时绑定归属和用途。引用只能是 64 位十六进制，不能指定路径。
String _fingerprint(String role, String kind, Uint8List image) => sha256
    .convert(
      utf8.encode('ondra-appearance/$role/$kind/${sha256.convert(image)}'),
    )
    .toString();

bool _matches(String role, String kind, String ref, Uint8List bytes) =>
    bytes.length >= 24 &&
    bytes.length <= _limit &&
    ByteData.sublistView(bytes).getUint64(0) == 0x89504e470d0a1a0a &&
    _fingerprint(role, kind, bytes) == ref;

Future<Uint8List> _verified(
  File file,
  String role,
  String kind,
  String ref,
) async {
  if (_type(file.path) != FileSystemEntityType.file ||
      file.lengthSync() > _limit) {
    throw const FormatException();
  }
  final bytes = await file.readAsBytes();
  if (!_matches(role, kind, ref, bytes)) throw const FormatException();
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (descriptor.width > 2048 || descriptor.height > 2048) {
        throw const FormatException();
      }
      final codec = await descriptor.instantiateCodec();
      try {
        if (codec.frameCount != 1) throw const FormatException();
        (await codec.getNextFrame()).image.dispose();
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
  return bytes;
}

Future<RoleAppearance> loadImages(String id, RoleAppearance current) async {
  final role = _role(id);
  if (current.version == null || current.version!.$2 != id) {
    return const RoleAppearance(invalid: true);
  }
  final root = current.version!.$1;
  Future<AppearanceLayer> load(AppearanceLayer layer, String kind) async {
    final ref = layer.ref;
    if (ref == null) return layer;
    try {
      final file = File('${_folder(root, role).path}/$kind-$ref.png');
      return AppearanceLayer(
        tone: layer.tone,
        ref: ref,
        image: await _verified(file, role, kind, ref),
      );
    } catch (_) {
      return layer;
    }
  }

  return RoleAppearance(
    version: current.version,
    card: await load(current.card, 'cover'),
    chat: await load(current.chat, 'chat'),
  );
}

Future<RoleAppearance> save(
  String id,
  RoleAppearance original,
  RoleAppearance next,
  bool Function() valid,
) async {
  final root = preferencesDirectory;
  final role = _role(id);
  // 已提交的历史副本只由确认清空全部资料处理。失败时只回收本事务独占创建的文件。
  final pending = <File, File>{};
  final created = <File>[];
  void check() {
    if (!valid() ||
        original.invalid ||
        original.version == null ||
        settings(id).version != original.version) {
      throw StateError('外观或会话已变更');
    }
  }

  Future<AppearanceLayer> stage(
    String kind,
    AppearanceLayer old,
    AppearanceLayer layer,
  ) async {
    if (identical(layer, old)) return old;
    check();
    final bytes = layer.image;
    String? ref;
    if (bytes != null) {
      if (bytes.length > _limit) throw const FormatException();
      ref = _fingerprint(role, kind, bytes);
      final folder = _folder(root, role, create: true);
      final file = File('${folder.path}/$kind-$ref.png');
      if (_type(file.path) == FileSystemEntityType.notFound) {
        final temp = File(
          '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
        )..createSync(exclusive: true);
        pending[temp] = file;
        await temp.writeAsBytes(bytes, flush: true);
        _folder(root, role);
        await _verified(temp, role, kind, ref);
      } else {
        await _verified(file, role, kind, ref);
      }
    }
    return AppearanceLayer(image: bytes, ref: ref, tone: layer.tone);
  }

  late RoleAppearance committed;
  try {
    final card = await stage('cover', original.card, next.card);
    final chat = await stage('chat', original.chat, next.chat);
    // 同一 UI isolate 上最后一次检查、重读合并与原子替换之间不能 await。
    check();
    final all = _read(root);
    if (_parse(root, id, all).version != original.version) {
      throw StateError('偏好已变更');
    }
    final data = {
      if (chat.tone != null) 'chatTone': chat.tone,
      if (card.ref != null) 'cover': card.ref,
      if (chat.ref != null) 'chat': chat.ref,
    };
    if (card.tone == null) {
      all.remove(_toneKey(id));
    } else {
      all[_toneKey(id)] = '${card.tone}';
    }
    if (data.isEmpty) {
      all.remove(_key(id));
    } else {
      all[_key(id)] = jsonEncode(data);
    }
    final updated = _parse(root, id, all);
    committed = RoleAppearance(
      version: updated.version,
      card: card,
      chat: chat,
    );
    // 先校验两项，再在同一同步段落中发布新文件和偏好，避免临时图被另一提交复用。
    for (final entry in pending.entries) {
      _folder(root, role);
      if (_type(entry.key.path) != FileSystemEntityType.file ||
          _type(entry.value.path) != FileSystemEntityType.notFound) {
        throw const FileSystemException('外观文件已变更');
      }
      entry.key.renameSync(entry.value.path);
      created.add(entry.value);
    }
    replacePrivateText(File('$root/prefs.json'), jsonEncode(all));
  } catch (_) {
    for (final file in [...pending.keys, ...created]) {
      _discard(file, root, role);
    }
    rethrow;
  }
  return committed;
}

void _discard(File file, String root, String role) {
  try {
    _folder(root, role);
    if (_type(file.path) == FileSystemEntityType.file) file.deleteSync();
  } on FileSystemException {
    // 本次未提交的新副本清理失败；下次「清空全部数据」会整目录删除。
  }
}
