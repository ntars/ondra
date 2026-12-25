import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:yaml/yaml.dart';

import '../../../../../../app/home_dir.dart';
import '../../../contracts/persona_model.dart';

/// 旧目录继续供 UI/备份读取，标准 ZIP 供内核 user/personas 扫描。
/// 两份都准备、验证完才发布；失败逆序回滚，绝不复用用户的残留目录。
class PersonaStore {
  PersonaStore({
    String? home,
    this.userSubdir = 'personas',
    this.transactionHook,
  }) : home = Directory(home ?? '$ondraUserHome/.ondra').absolute.path;

  /// 数据根（不是操作系统 HOME）；注入临时目录即可隔离全部包操作。
  final String home;
  final String userSubdir;

  /// 故障注入点；生产环境留空。用于验证第二份发布失败时的回滚。
  final Future<void> Function(String step)? transactionHook;
  String get root => '$home/personas';
  String get kernelRoot => '$home/user/$userSubdir';

  static const maxArchiveBytes = 32 * 1024 * 1024;
  static int? get roleLimit =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS ? 10 : null;
  static const maxEntryBytes = 4 * 1024 * 1024;
  static const maxEntries = 2048;
  static Future<void> _pending = Future<void>.value();

  // 同一进程内的包操作依次执行，不让目录和内核 ZIP 交错发布。
  Future<T> _serial<T>(Future<T> Function() action) async {
    final previous = _pending;
    final done = Completer<void>();
    _pending = done.future;
    await previous;
    try {
      return await action();
    } finally {
      done.complete();
    }
  }

  List<String> installedSlugs() {
    try {
      _roots(create: false, kernel: false);
      if (!Directory(root).existsSync()) return const [];
      final slugs = <String>[];
      for (final e in Directory(root).listSync(followLinks: false)) {
        final slug = _basename(e.path);
        if (e is Directory &&
            isSafePersonaSlug(slug) &&
            readInstalled(slug) != null) {
          slugs.add(slug);
        }
      }
      return slugs..sort();
    } catch (_) {
      return const [];
    }
  }

  // 不同桌面进程无法共用 _pending。核对身份和剩余名额、发布、回滚
  // 都持有同一把文件锁。崩溃后系统释放锁，无须删除锁文件再抢占。
  RandomAccessFile? _beginWrite() {
    _roots(create: true);
    if (roleLimit == null) return null;
    final path = '$home/.persona-write.lock';
    final type = _type(path);
    if (type != FileSystemEntityType.file &&
        type != FileSystemEntityType.notFound) {
      throw const FormatException('人设包写入锁不是普通文件。');
    }
    final file = File(path).openSync(mode: FileMode.append);
    try {
      file.lockSync(FileLock.exclusive);
      return file;
    } on FileSystemException {
      file.closeSync();
      throw const FormatException('另一处正在更新人设包，请稍后重试。');
    }
  }

  OndraPersona? readInstalled(String slug) {
    if (!isSafePersonaSlug(slug)) return null;
    try {
      _roots(create: false, kernel: false);
      return _readDirectory('$root/$slug', slug);
    } catch (_) {
      return null;
    }
  }

  Future<PersonaInstall> install({
    required String archivePath,
    required Set<String> builtInSlugs,
    PublishPersona? publishPersona,
  }) => _serial(() async {
    final work = <Directory>[];
    RandomAccessFile? lock;
    var retainRecovery = false;
    try {
      lock = _beginWrite();
      final local = await Directory(root).createTemp('.persona-');
      work.add(local);
      final incoming = '${local.path}/incoming';
      final packDir = await _stageSource(archivePath, incoming);
      final fallback = packDir == incoming
          ? _archiveStem(archivePath.replaceFirst(RegExp(r'[\\/]+$'), ''))
          : _basename(packDir);
      final files = _validatedFiles(packDir);
      final skill = files['SKILL.md'];
      if (skill == null) throw const FormatException('包中缺少 SKILL.md。');
      final meta = files['meta.json'];
      // 只为缺少声明的通用 Skill 补充元数据。已有声明照原规则校验，
      // 不用自动生成的字段掩盖作者的错误或替换原件。
      if (meta == null) {
        if (files.keys.any((path) => path.toLowerCase() == 'meta.json')) {
          throw const FormatException('请使用小写的 meta.json 文件名。');
        }
        final source = await skill.readAsString();
        final id = await _contentId(files);
        await File('$packDir/meta.json').writeAsString(
          jsonEncode({
            'slug': id,
            'name': _skillName(source, fallback, id),
            'version': '1',
          }),
        );
      }
      final decoded = jsonDecode(File('$packDir/meta.json').readAsStringSync());
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('meta.json 顶层应为对象。');
      }
      final declared = decoded['slug'];
      if (declared != null && declared is! String) {
        throw const FormatException('meta.slug 应为字符串。');
      }
      final slug = declared is String && declared.trim().isNotEmpty
          ? declared.trim()
          : isSafePersonaSlug(fallback) &&
                resolvePersonaId(decoded, fallback) != null
          ? fallback
          : await _contentId(files);
      final persona = _readDirectory(packDir, slug);
      await _checkIdentity(persona, builtInSlugs);
      final kernel = await Directory(kernelRoot).createTemp('.persona-');
      work.add(kernel);
      final zip = '${kernel.path}/incoming.skill.zip';
      await _zip('pack', packDir, zip, id: persona.id);
      await _commit(
        [
          _Swap('$root/$slug', packDir, '${local.path}/previous', true),
          _Swap(
            '$kernelRoot/$slug.skill.zip',
            zip,
            '${kernel.path}/previous',
            false,
          ),
        ],
        guarded: publishPersona == null
            ? null
            : (publish) => publishPersona(persona.id, publish),
      );
      return PersonaInstall(
        ok: true,
        slug: slug,
        id: persona.id,
        message: '已装好「${persona.name}」，内核包已同步。',
      );
    } catch (e) {
      retainRecovery = e is _RecoveryNeeded;
      return PersonaInstall(ok: false, message: '导入失败：$e');
    } finally {
      lock?.closeSync();
      if (!retainRecovery) await _cleanup(work);
    }
  });

  /// 兼容旧版本只有目录、或备份恢复的包：选用前验证并生成内核 ZIP。
  /// 不迁移、不删除旧目录，也不更改 profile 的路径/安全设置。
  Future<PersonaInstall> ensureKernelPack(String slug) => _serial(() async {
    final work = <Directory>[];
    RandomAccessFile? lock;
    var retainRecovery = false;
    try {
      _requireSlug(slug);
      lock = _beginWrite();
      final p = _readDirectory('$root/$slug', slug);
      await _checkIdentity(p, const {});
      final stage = await Directory(kernelRoot).createTemp('.persona-');
      work.add(stage);
      final zip = '${stage.path}/incoming.skill.zip';
      await _zip('pack', '$root/$slug', zip, id: p.id);
      await _commit([
        _Swap(
          '$kernelRoot/$slug.skill.zip',
          zip,
          '${stage.path}/previous',
          false,
        ),
      ]);
      return PersonaInstall(ok: true, slug: slug, id: p.id, message: '内核包已同步。');
    } catch (e) {
      retainRecovery = e is _RecoveryNeeded;
      return PersonaInstall(ok: false, message: '同步失败：$e');
    } finally {
      lock?.closeSync();
      if (!retainRecovery) await _cleanup(work);
    }
  });

  Future<PersonaInstall> export(String slug, {required String targetZip}) =>
      _serial(() async {
        try {
          _requireSlug(slug);
          _roots(create: false, kernel: false);
          final p = _readDirectory('$root/$slug', slug);
          // 同目录临时 ZIP + 不覆盖的原子发布，失败不留下半包。
          await _zip(
            'export',
            '$root/$slug',
            File(targetZip).absolute.path,
            id: p.id,
          );
          return PersonaInstall(
            ok: true,
            slug: slug,
            id: p.id,
            message: '已导出：$targetZip',
          );
        } catch (e) {
          return PersonaInstall(ok: false, message: '导出失败：$e');
        }
      });

  Future<PersonaInstall> remove(String slug, {required bool builtIn}) =>
      _serial(() async {
        final work = <Directory>[];
        RandomAccessFile? lock;
        var retainRecovery = false;
        try {
          _requireSlug(slug);
          if (builtIn) throw const FormatException('内置包不能删除。');
          lock = _beginWrite();
          if (_type('$root/$slug') != FileSystemEntityType.directory) {
            throw const FormatException('这个包不在用户目录里，或是符号链接。');
          }
          final local = await Directory(root).createTemp('.persona-');
          work.add(local);
          final kernel = await Directory(kernelRoot).createTemp('.persona-');
          work.add(kernel);
          await _commit([
            _Swap('$root/$slug', null, '${local.path}/previous', true),
            _Swap(
              '$kernelRoot/$slug.skill.zip',
              null,
              '${kernel.path}/previous',
              false,
            ),
          ]);
          return PersonaInstall(
            ok: true,
            slug: slug,
            message: '已删除人设包「$slug」，聊天记录和记忆已保留。',
          );
        } catch (e) {
          retainRecovery = e is _RecoveryNeeded;
          return PersonaInstall(ok: false, message: '删除失败：$e');
        } finally {
          lock?.closeSync();
          if (!retainRecovery) await _cleanup(work);
        }
      });

  Future<void> _checkIdentity(OndraPersona p, Set<String> builtIn) async {
    if (builtIn.any(
      (s) => s.toLowerCase() == p.slug.toLowerCase() || s.toLowerCase() == p.id,
    )) {
      throw const FormatException('内置包不能被覆盖。');
    }
    for (final slug in installedSlugs()) {
      final installedId = readInstalled(slug)?.id;
      if (slug == p.slug) {
        if (installedId != p.id) {
          throw FormatException('目录「$slug」属于其他角色，请为新角色使用不同的目录名。');
        }
        continue;
      }
      if (installedId == p.id || slug.toLowerCase() == p.slug.toLowerCase()) {
        throw FormatException('目录「$slug」已使用内核 ID「${p.id}」。');
      }
    }
    // 用户可能直接放过 ZIP 或恢复过 user/ 备份。不同文件的同 ID 会按
    // loader 排序互相遮蔽，不能声称新导入的那个一定会被选中。
    for (final entry in Directory(kernelRoot).listSync(followLinks: false)) {
      final name = _basename(entry.path);
      if (!name.toLowerCase().endsWith('.skill.zip') || entry is Directory) {
        continue;
      }
      if (entry is! File) throw FormatException('已有内核包不是普通文件：$name');
      final meta = jsonDecode(
        await _zip('inspect', entry.path, ''),
      ) as Map<String, dynamic>;
      final id = resolvePersonaId(meta, _archiveStem(name));
      if (name.toLowerCase() == '${p.slug}.skill.zip'.toLowerCase()) {
        if (id != p.id || name != '${p.slug}.skill.zip') {
          throw FormatException('内核包「$name」与新包的身份或文件名不一致，已保留原包。');
        }
      } else if (id == p.id) {
        throw FormatException('内核包「$name」已使用 ID「${p.id}」，请先处理重名包。');
      }
    }
  }

  static FileSystemEntityType _type(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false);

  void _roots({required bool create, bool kernel = true}) {
    _requireSlug(userSubdir);
    for (final path in [
      home,
      root,
      if (kernel) '$home/user',
      if (kernel) kernelRoot,
    ]) {
      final type = _type(path);
      if (type == FileSystemEntityType.notFound) {
        if (create) Directory(path).createSync(recursive: true);
      } else if (type != FileSystemEntityType.directory) {
        throw FormatException('数据目录不是普通目录（不允许符号链接）：$path');
      }
    }
  }

  static void _requireSlug(String slug) {
    if (!isSafePersonaSlug(slug)) {
      throw const FormatException('slug 不合法：禁止穿越、隐藏目录和路径分隔符。');
    }
  }

  /// 选文件只读取那一个文件，只有明确选择目录才带上它的附件。
  static Future<String> _stageSource(String source, String target) async {
    final kind = _type(source);
    if (kind == FileSystemEntityType.directory) {
      final dir = Directory(source).absolute;
      final path = dir.path.replaceFirst(RegExp(r'[\\/]+$'), '');
      if (_type('$path/SKILL.md') != FileSystemEntityType.file) {
        throw const FormatException('请选择直接包含 SKILL.md 的人设目录。');
      }
      final prefix = '${dir.resolveSymbolicLinksSync()}/'
          .replaceAll('\\', '/')
          .toLowerCase();
      final destination = Directory(target).parent
          .resolveSymbolicLinksSync()
          .replaceAll('\\', '/')
          .toLowerCase();
      if ('$destination/'.startsWith(prefix)) {
        throw const FormatException('人设目录不能包含空谷的数据目录。');
      }
      final files = _validatedFiles(path);
      for (final entry in files.entries) {
        final dest = File('$target/${entry.key}');
        await dest.parent.create(recursive: true);
        await entry.value.copy(dest.path);
      }
      return target;
    }
    if (kind != FileSystemEntityType.file) {
      throw const FormatException('请选择普通文件或人设目录，不支持符号链接。');
    }
    final file = File(source);
    final lower = source.toLowerCase();
    if (file.lengthSync() > maxArchiveBytes) {
      throw const FormatException('包超过 32 MB 上限。');
    }
    final plain = lower.endsWith('.md') || lower.endsWith('.markdown');
    final skill = lower.endsWith('.skill');
    if (!plain &&
        !skill &&
        !lower.endsWith('.zip') &&
        !lower.endsWith('.ondra')) {
      throw const FormatException('支持 Markdown、.skill、.zip 和 .ondra。');
    }
    if (plain || (skill && !await _hasZipHeader(file))) {
      if (file.lengthSync() > maxEntryBytes) {
        throw const FormatException('人设文本超过 4 MB 上限。');
      }
      await Directory(target).create();
      await file.copy('$target/SKILL.md');
      return target;
    }
    await _zip('extract', file.absolute.path, target);
    return _packDirectory(target);
  }

  static Future<bool> _hasZipHeader(File file) async {
    final header = await file.open();
    try {
      final bytes = await header.read(4);
      return bytes.length >= 4 &&
          bytes[0] == 0x50 &&
          bytes[1] == 0x4b &&
          bytes[2] == 3 &&
          bytes[3] == 4;
    } finally {
      await header.close();
    }
  }

  // 两个同名 SKILL.md 不能共用身份。打包顺序、外层目录、压缩格式
  // 不参与计算，正文或附件内容不同则可并存。
  static Future<String> _contentId(Map<String, File> files) async {
    final parts = <String, String>{};
    for (final path in files.keys.toList()..sort()) {
      parts[path] = (await sha256.bind(files[path]!.openRead()).first)
          .toString();
    }
    final digest = sha256.convert(utf8.encode(jsonEncode(parts))).toString();
    return 'skill-${digest.substring(0, 24)}';
  }

  static String _skillName(String text, String fallback, String id) {
    final header = RegExp(r'^---[ \t]*\r?\n([\s\S]*?)\r?\n---[ \t]*\r?(?:\n|$)')
        .firstMatch(text.length > 16384 ? text.substring(0, 16384) : text);
    String? name;
    if (header != null) {
      try {
        final meta = loadYaml(header.group(1)!);
        if (meta is YamlMap && meta['name'] is String) name = meta['name'];
      } on YamlException {
        // Markdown 分隔线也可能是普通正文，不要求作者写 YAML。
      }
    }
    final title = RegExp(
      r'^#\s+(.+)$',
      multiLine: true,
    ).firstMatch(text)?.group(1);
    for (final value in [
      name,
      title,
      if (fallback.toLowerCase() != 'skill') fallback,
    ]) {
      final label = value?.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (label != null && label.isNotEmpty) {
        return String.fromCharCodes(label.runes.take(80));
      }
    }
    return 'Skill ${id.substring(6, 12)}';
  }

  static Map<String, File> _validatedFiles(String path) {
    if (_type(path) != FileSystemEntityType.directory) {
      throw const FormatException('人设包目录不存在或是符号链接。');
    }
    var count = 0;
    var bytes = 0;
    final seen = <String>{};
    final files = <String, File>{};
    for (final e in Directory(
      path,
    ).listSync(recursive: true, followLinks: false)) {
      if (++count > maxEntries || (e is! Directory && e is! File)) {
        throw const FormatException('包条目过多或包含符号链接/特殊文件。');
      }
      // Windows 的 listSync 返回反斜杠路径——先归一成 / 再校验，否则
      // 合法条目会被当成「含反斜杠」整包拒绝（alpha.10 审查：Windows 上
      // 人设导入必失败）。
      final rel = e.path
          .substring(path.length + 1)
          .replaceAll(Platform.pathSeparator, '/');
      if (!seen.add(rel.toLowerCase()) ||
          rel.contains('\\') ||
          rel.contains(':') ||
          rel.split('/').any(_unsafeSegment)) {
        throw const FormatException('包路径重复或不安全。');
      }
      if (e is File) {
        files[rel] = e;
        final size = e.lengthSync();
        bytes += size;
        if (size > maxEntryBytes || bytes > maxArchiveBytes) {
          throw const FormatException('包文件超过大小上限。');
        }
      }
    }
    return files;
  }

  static OndraPersona _readDirectory(String path, String slug) {
    _requireSlug(slug);
    final files = _validatedFiles(path);
    for (final name in ['meta.json', 'SKILL.md']) {
      if (!files.containsKey(name)) {
        throw FormatException('缺少普通文件 $name。');
      }
    }
    final meta = jsonDecode(File('$path/meta.json').readAsStringSync());
    if (meta is! Map<String, dynamic>) {
      throw const FormatException('meta.json 顶层应为对象。');
    }
    final text = files['SKILL.md']!.readAsStringSync();
    if (text.contains('\x00') || text.contains('\ufffd')) {
      throw const FormatException('SKILL.md 应为可读取的 UTF-8 文本。');
    }
    return parsePersona(
      meta: meta,
      skillMarkdown: text,
      assetDir: path,
      builtIn: false,
      storageSlug: slug,
    );
  }

  static String _packDirectory(String path) {
    if (File('$path/SKILL.md').existsSync()) return path;
    final entries = Directory(path).listSync(followLinks: false);
    if (entries.length == 1 &&
        entries.single is Directory &&
        File('${entries.single.path}/SKILL.md').existsSync()) {
      return entries.single.path;
    }
    throw const FormatException('根目录或唯一一层子目录中应包含 SKILL.md。');
  }

  Future<void> _commit(
    List<_Swap> swaps, {
    Future<void> Function(Future<void> Function() publish)? guarded,
  }) async {
    // 预先检查所有目标，拒绝把目录、链接当成旧 ZIP 覆盖。
    for (final s in swaps) {
      final type = _type(s.target);
      if (type != FileSystemEntityType.notFound &&
          type !=
              (s.directory
                  ? FileSystemEntityType.directory
                  : FileSystemEntityType.file)) {
        throw FormatException('目标类型不安全：${s.target}');
      }
    }
    Future<void> publish() async {
      for (var i = 0; i < swaps.length; i++) {
        final s = swaps[i];
        if (_type(s.target) != FileSystemEntityType.notFound) {
          await s.rename(s.target, s.backup);
          s.saved = true;
        }
        await transactionHook?.call('backed-up-$i');
        if (s.incoming != null) {
          await s.rename(s.incoming!, s.target);
          s.published = true;
        }
        await transactionHook?.call('published-$i');
      }
    }

    try {
      if (guarded == null) {
        await publish();
      } else {
        await guarded(publish);
      }
    } catch (error) {
      final recoveryErrors = <String>[];
      for (final s in swaps.reversed) {
        try {
          if (s.published) {
            if (s.directory) {
              await Directory(s.target).delete(recursive: true);
            } else {
              await File(s.target).delete();
            }
          }
          if (s.saved) await s.rename(s.backup, s.target);
        } catch (e) {
          recoveryErrors.add('${s.backup}: $e');
        }
      }
      if (recoveryErrors.isNotEmpty) {
        throw _RecoveryNeeded('发布失败：$error；旧包保留在 ${recoveryErrors.join('; ')}');
      }
      rethrow;
    }
  }

  static Future<void> _cleanup(List<Directory> work) async {
    for (final dir in work.reversed) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {
        // 只清理由 createTemp 创建的私有目录；绝不扫描/删除其它残留。
      }
    }
  }

  /// ZIP 解包/打包。原来调用外部 python3 脚本：Windows 安装包不带 python3，
  /// 且 Windows Python 通常没有 `os.O_NOFOLLOW`——alpha.10 审查第 25 项，
  /// 自定义人设导入在普通 Windows 上必失败。改为 Dart 实现（archive 包，
  /// 工程已有），安全边界用同构检查保留：
  /// - 包大小上限与条目数上限（maxArchiveBytes / maxEntries）；
  /// - 条目名拒绝绝对路径与 `..` 穿越；
  /// - 拒绝加密条目（flag_bits & 1 对应 archive 的 isEncrypted 语义，
  ///   archive 4.x 直接在 decode 阶段对不支持的压缩抛异常）。
  static Future<String> _zip(
    String mode,
    String source,
    String target, {
    String? id,
  }) async {
    if (mode == 'extract' || mode == 'inspect') {
      if (File(source).lengthSync() > maxArchiveBytes) {
        throw const FormatException('包超过 32 MB 上限。');
      }
      final bytes = await File(source).readAsBytes();
      if (bytes.length > maxArchiveBytes) {
        throw const FormatException('包超过 32 MB 上限。');
      }
      if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
        throw const FormatException('不是标准 ZIP 包。');
      }
      final Archive archive;
      try {
        // 解码时核对目录，之后读取各条目时由 verify 校验 CRC。
        final decoder = ZipDecoder();
        archive = decoder.decodeBytes(bytes, verify: true);
        final headers = decoder.directory.fileHeaders;
        if (headers.length != archive.length) {
          throw const FormatException('ZIP 内有重复条目。');
        }
        for (final header in headers) {
          final entry = archive.find(header.filename);
          if (entry == null ||
              header.uncompressedSize != entry.size ||
              header.generalPurposeBitFlag & 1 != 0) {
            throw const FormatException('ZIP 异常条目或加密条目。');
          }
        }
      } catch (e) {
        throw FormatException('ZIP 校验失败：损坏或伪造的包（$e）');
      }
      _validateArchive(archive);
      if (mode == 'inspect') {
        final candidates = archive.where(
          (e) =>
              e.isFile && RegExp(r'^(?:[^/]+/)?meta\.json$').hasMatch(e.name),
        );
        if (candidates.length != 1) {
          throw FormatException('已有内核包的 meta.json 不明确：${_basename(source)}');
        }
        return utf8.decode(candidates.single.content);
      }
      for (final entry in archive) {
        if (entry.isDirectory ||
            entry.name.startsWith('__MACOSX/') ||
            _basename(entry.name) == '.DS_Store') {
          continue;
        }
        final out = File('$target/${entry.name}');
        await out.parent.create(recursive: true);
        await out.writeAsBytes(entry.content);
      }
      return target;
    }
    // pack：把目录打成标准 ZIP（meta.json 由调用方准备）。目标已存在
    // 直接失败——原 python 版用 os.link 的原子语义保证「绝不覆盖用户
    // 已有的文件/链接」（alpha.10 测试：导出不覆盖）。
    if (mode == 'pack' && File(target).existsSync()) {
      throw const FormatException('目标文件已存在，未覆盖。');
    }
    // export：先打到同目录临时文件，再原子发布——任何失败不留下半包，
    // 目标已有文件/链接时不覆盖（os.link 语义：link 在存在时失败）。
    if (mode == 'export') {
      final t = File(target);
      if (t.existsSync() || FileSystemEntity.isLinkSync(target)) {
        throw const FormatException('目标文件已存在，未覆盖。');
      }
      final parent = Directory(t.parent.path);
      final stage = await parent.createTemp('.persona-export-');
      final stagedZip = File('${stage.path}/pack.skill.zip');
      try {
        await _zip('pack', source, stagedZip.path, id: id);
        // 同目录 rename 是原子的：目标不存在时发布成功，失败不留半包。
        await stagedZip.rename(target);
        return target;
      } finally {
        try {
          await stage.delete(recursive: true);
        } catch (_) {}
      }
    }
    final dir = Directory(source);
    final encoder = ZipEncoder();
    final archive = Archive();
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final rel = entity.path
          .substring(dir.path.length + 1)
          .replaceAll('\\', '/');
      final name = id == null || id.isEmpty ? rel : '$id/$rel';
      archive.addFile(
        ArchiveFile(name, entity.lengthSync(), await entity.readAsBytes()),
      );
    }
    final bytes = encoder.encode(archive);
    if (bytes.isEmpty || bytes.length > maxArchiveBytes) {
      throw const FormatException('ZIP 打包失败或超过 32 MB 上限。');
    }
    await File(target).writeAsBytes(bytes, flush: true);
    return target;
  }

  static final _deviceName = RegExp(
    r'^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$)',
    caseSensitive: false,
  );

  static bool _unsafeSegment(String part) =>
      part.isEmpty ||
      part.endsWith(' ') ||
      part.endsWith('.') ||
      part.length > 255 ||
      _deviceName.hasMatch(part);

  /// 移植原 python 校验的 paths()：全部条目在第一次磁盘写入之前检查。
  static void _validateArchive(Archive archive) {
    if (archive.isEmpty || archive.length > maxEntries) {
      throw const FormatException('空包或条目过多，未解压。');
    }
    final seen = <String, bool>{};
    var total = 0;
    for (final entry in archive) {
      final name = entry.name;
      final type = entry.mode & 0xf000;
      if (entry.isSymbolicLink ||
          (type != 0 && type != 0x8000 && type != 0x4000)) {
        throw FormatException('ZIP 不允许符号链接或特殊文件：$name');
      }
      if (name.isEmpty ||
          name.length > 1024 ||
          name.contains('\\') ||
          name.contains(':') ||
          name.codeUnits.any((c) => c < 32 || c == 127)) {
        throw FormatException('ZIP 内有不安全的路径：$name');
      }
      final parts = name.replaceAll(RegExp(r'/+$'), '').split('/');
      for (final part in parts) {
        if (_unsafeSegment(part)) {
          throw FormatException('ZIP 内有穿越或歧义路径：$name');
        }
      }
      final keyFolded = parts.join('/').toLowerCase();
      if (seen.containsKey(keyFolded)) {
        throw FormatException('ZIP 内有重复路径：$name');
      }
      seen[keyFolded] = entry.isFile;
      if (entry.size > maxEntryBytes) {
        throw FormatException('ZIP 条目超过大小限制：$name');
      }
      if (entry.isDirectory && entry.size != 0) {
        throw FormatException('目录条目带内容：$name');
      }
      total += entry.size;
      if (total > maxArchiveBytes) {
        throw const FormatException('包展开后超过大小上限。');
      }
    }
    for (final key in seen.keys) {
      final parts = key.split('/');
      for (var i = 1; i < parts.length; i++) {
        final parent = parts.sublist(0, i).join('/');
        if (seen[parent] == true) {
          throw FormatException('文件与目录路径碰撞：$parent');
        }
      }
    }
  }

  static String _basename(String path) => personaBasename(path);
  static String _archiveStem(String path) => _basename(path).replaceFirst(
    RegExp(
      r'\.(skill\.zip|zip|skill|ondra|md|markdown)$',
      caseSensitive: false,
    ),
    '',
  );
}

class _Swap {
  _Swap(this.target, this.incoming, this.backup, this.directory);
  final String target;
  final String? incoming;
  final String backup;
  final bool directory;
  bool saved = false;
  bool published = false;
  Future<void> rename(String from, String to) async {
    if (directory) {
      await Directory(from).rename(to);
    } else {
      await File(from).rename(to);
    }
  }
}

class _RecoveryNeeded implements Exception {
  _RecoveryNeeded(this.message);
  final String message;
  @override
  String toString() => message;
}

class PersonaInstall {
  const PersonaInstall({
    required this.ok,
    required this.message,
    this.slug,
    this.id,
  });
  final bool ok;
  final String message;
  final String? slug;
  final String? id;
}
