import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/app/prefs.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/persona_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/persona_model.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/persona_store.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/profile_config_io.dart';

class _Bundle extends CachingAssetBundle {
  _Bundle({this.skill = '# Built in\nContent'});
  String? skill;
  final String slug = 'built-in';
  @override
  Future<ByteData> load(String key) async {
    final values = <String, String>{
      'assets/personas/index.json': jsonEncode({
        'packs': [slug],
        'builtIn': [slug],
        'default': slug,
      }),
      'assets/personas/$slug/meta.json': jsonEncode({
        'slug': slug,
        'name': 'Built in',
      }),
      'assets/personas/$slug/SKILL.md': ?skill,
    };
    final value = values[key];
    if (value == null) throw StateError('missing asset: $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(value)));
  }
}

const _makeZip = r'''
import json, stat, struct, sys, zipfile
path, spec = sys.argv[1], json.load(open(sys.argv[2], encoding='utf-8'))
with zipfile.ZipFile(path, 'w', compression=zipfile.ZIP_DEFLATED) as z:
    for entry in spec['entries']:
        info = zipfile.ZipInfo(entry['name'].replace('\x00', '!'))
        info.filename = entry['name'].replace('\x00', '!')  # keep literal backslashes on Windows
        info.create_system = 3
        info.external_attr = (stat.S_IFLNK | 0o777 if entry.get('link') else stat.S_IFREG | 0o600) << 16
        info.compress_type = zipfile.ZIP_DEFLATED if entry.get('repeat') else zipfile.ZIP_STORED
        content = entry.get('text', 'data').encode('utf-8')
        if entry.get('repeat'):
            content = b'x' * entry['repeat']
        z.writestr(info, content)
if any('\x00' in entry['name'] for entry in spec['entries']):
    data = open(path, 'rb').read().replace(b'nul!name', b'nul\x00name')
    open(path, 'wb').write(data)
if spec.get('corrupt'):
    with zipfile.ZipFile(path) as z:
        info = z.infolist()[-1]
        offset = info.header_offset
    with open(path, 'r+b') as f:
        f.seek(offset + 26)
        name_len, extra_len = struct.unpack('<HH', f.read(4))
        f.seek(offset + 30 + name_len + extra_len)
        b = f.read(1)
        f.seek(-1, 1)
        f.write(bytes([b[0] ^ 1]))
if spec.get('oversize'):
    data = bytearray(open(path, 'rb').read())
    cd = data.find(b'PK\x01\x02')
    struct.pack_into('<I', data, cd + 24, 4194305)
    open(path, 'wb').write(data)
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late PersonaStore store;
  var sequence = 0;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('ondra-persona-test-');
    store = PersonaStore(home: '${temp.path}/data');
    // 兜底隔离；客户端本身的 home/store 注入也会关闭真实 prefs/profile 访问。
    setPrefHome(temp.path);
    debugProfileConfigFileOverride = '${temp.path}/cordis.patch.yml';
  });
  tearDown(() {
    setPrefHome(null);
    debugProfileConfigFileOverride = null;
    temp.deleteSync(recursive: true);
  });

  Future<String> archive({
    String slug = 'hero',
    Object? meta,
    String? skill = '# Hero\n> 一句话内核：test persona',
    String wrapper = '',
    List<Map<String, Object?>> extra = const [],
    bool corrupt = false,
    bool oversize = false,
    String? filename,
  }) async {
    final path = '${temp.path}/${filename ?? 'pack-${sequence++}.skill.zip'}';
    final prefix = wrapper.isEmpty ? '' : '$wrapper/';
    // spec 走临时文件而不是命令行参数：Windows 命令行上限 32K，条目数上限
    // 用例要传 2048 个条目，内联 JSON 会触发 “filename or extension too long”。
    final specFile = File('${temp.path}/spec-${sequence++}.json');
    await specFile.writeAsString(
      jsonEncode({
        'entries': [
          {
            'name': '${prefix}meta.json',
            'text': jsonEncode(meta ?? {'slug': slug, 'name': 'Hero'}),
          },
          if (skill != null) {'name': '${prefix}SKILL.md', 'text': skill},
          {
            'name': '${prefix}references/context.txt',
            'text': 'unchanged reference',
          },
          ...extra,
        ],
        'corrupt': corrupt,
        'oversize': oversize,
      }),
    );
    final result = await Process.run(
      Platform.isWindows ? 'python' : 'python3',
      ['-I', '-c', _makeZip, path, specFile.path],
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return path;
  }

  Future<PersonaInstall> install(
    String path, {
    Set<String> builtIn = const {},
  }) => store.install(archivePath: path, builtInSlugs: builtIn);

  test('桌面含内置共十个名额，满额导入不落盘，仍可更新原包和释放名额', () async {
    var selected = 'built-in';
    final client = PersonaClient(
      store: store,
      bundle: _Bundle(),
      configReader: (_, key) => key == 'active-persona' ? selected : null,
      configWriter: (_, _, id) {
        selected = id as String;
        return true;
      },
    )..activateChat = (_, save) => save();
    addTearDown(client.dispose);
    Future<PersonaIoResult> addPack(String id, String line) async {
      final dir = Directory('${temp.path}/src/$id')..createSync(recursive: true);
      File('${dir.path}/meta.json')
          .writeAsStringSync(jsonEncode({'slug': id, 'name': id}));
      File('${dir.path}/SKILL.md').writeAsStringSync('# $id\n\n$line');
      return client.importPack(archivePath: dir.path);
    }

    for (var n = 1; n <= 9; n++) {
      final result = await addPack('role-$n', '第一版');
      expect(result.ok, isTrue, reason: result.message);
    }
    expect(client.packs, hasLength(10));
    expect(selected, 'role-9');
    final rejected = await addPack('new-role', '不应写入');
    expect(rejected.ok, isFalse);
    expect(rejected.message, contains('10'));
    expect(Directory('${store.root}/new-role').existsSync(), isFalse);
    expect(File('${store.kernelRoot}/new-role.skill.zip').existsSync(), isFalse);
    expect(client.active.id, 'role-9');
    expect(selected, 'role-9');
    expect((await addPack('role-3', '第二版')).ok, isTrue);
    expect(File('${store.root}/role-3/SKILL.md').readAsStringSync(), contains('第二版'));
    expect(client.installed, hasLength(10));
    expect((await client.remove('role-3')).ok, isTrue);
    expect((await addPack('new-role', '现在有名额')).ok, isTrue);
    expect(client.installed, hasLength(10));
    expect(client.active.id, 'new-role');
  });

  test('两处同时导入不同人设，最后一个名额只发布一份目录和内核包', () async {
    for (var n = 1; n <= 8; n++) {
      final dir = Directory('${store.root}/role-$n')..createSync(recursive: true);
      File('${dir.path}/meta.json').writeAsStringSync('{"slug":"role-$n"}');
      File('${dir.path}/SKILL.md').writeAsStringSync('# 角色$n');
    }
    PersonaClient open() {
      final client = PersonaClient(
        home: store.home,
        bundle: _Bundle(),
        configWriter: (_, _, _) => true,
      );
      addTearDown(client.dispose);
      return client;
    }

    final first = open(), second = open();
    final a = await archive(slug: 'new-a');
    final b = await archive(slug: 'new-b');
    await Future.wait([first.load(), second.load()]);
    expect(first.packs, hasLength(9));
    final results = await Future.wait([
      first.importPack(archivePath: a),
      second.importPack(archivePath: b),
    ]);
    expect(results.where((r) => r.ok), hasLength(1));
    expect(results.singleWhere((r) => !r.ok).message, contains('10'));
    await first.reload();
    expect(first.installed, hasLength(10));
    final winner = results.first.ok ? 'new-a' : 'new-b';
    expect(store.installedSlugs().where((s) => s.startsWith('new-')), [winner]);
    expect(
      Directory(store.kernelRoot).listSync().single.path,
      endsWith('$winner.skill.zip'),
    );
  });

  test('另一个进程持有人设写锁时不发布半包，进程退出后可以重试', () async {
    final path = await archive();
    Directory(store.home).createSync(recursive: true);
    final owner = await Process.start(
      Platform.isWindows ? 'python' : 'python3',
      [
        '-I',
        '-c',
        r'''
import os, sys
with open(sys.argv[1], 'a+b') as f:
    if os.name == 'nt':
        import msvcrt
        msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
    else:
        import fcntl
        fcntl.lockf(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
    print('locked', flush=True)
    sys.stdin.readline()
''',
        '${store.home}/.persona-write.lock',
      ],
    );
    try {
      final ready = owner.stdout.transform(utf8.decoder).transform(const LineSplitter());
      expect(await ready.first, 'locked');
      final blocked = await install(path);
      expect(blocked.ok, isFalse);
      expect(blocked.message, contains('正在更新人设包'));
      expect(store.installedSlugs(), isEmpty);
      expect(Directory(store.kernelRoot).listSync(), isEmpty);
    } finally {
      await owner.stdin.close();
      await owner.exitCode;
    }
    expect((await install(path)).ok, isTrue);
    expect(store.installedSlugs(), ['hero']);
  });

  test('恢复超额资料优先接回原角色，保留其余人设，空出名额后可以继续', () async {
    for (var n = 10; n <= 20; n++) {
      final dir = Directory('${store.root}/role-$n')..createSync(recursive: true);
      File('${dir.path}/meta.json').writeAsStringSync('{"slug":"role-$n","name":"旧友"}');
      File('${dir.path}/SKILL.md').writeAsStringSync('# 旧友\n\n原有资料 $n');
    }
    final client = PersonaClient(
      store: store,
      bundle: _Bundle(),
      configReader: (_, key) => key == 'active-persona' ? 'role-20' : null,
      configWriter: (_, _, _) => true,
    )..activateChat = (_, save) => save();
    addTearDown(client.dispose);
    await client.load();
    expect(client.installed, hasLength(12));
    expect(client.packs, hasLength(10));
    expect(client.active.id, 'role-20');
    expect(client.desktopStartId('role-19'), 'role-19');
    client.bindChat('role-19');
    expect(client.active.id, 'role-19');
    final held = client.deferred.first;
    expect((await client.switchTo(held.id)).ok, isFalse);
    expect(client.active.id, 'role-19');
    final output = '${temp.path}/held.skill.zip';
    expect((await client.exportPack(held.id, targetZip: output)).ok, isTrue);
    expect(File(output).existsSync(), isTrue);
    await client.reload();
    expect(client.packs.map((p) => p.id), contains('role-19'));
    expect((await client.remove('role-10')).ok, isTrue);
    expect(client.packs, hasLength(10));
    expect((await client.switchTo(held.id)).ok, isTrue);
    expect(client.active.id, held.id);
    expect(store.readInstalled(held.slug)?.id, held.id);
  });

  test('平铺与一层目录包往返，旧目录保留且内核 ZIP 可直接加载', () async {
    final result = await install(
      await archive(wrapper: 'Hero.skill', slug: 'Hero'),
    );
    expect(result.ok, isTrue, reason: result.message);
    expect(result.slug, 'Hero');
    expect(result.id, 'hero');
    expect(store.installedSlugs(), ['Hero']);
    expect(store.readInstalled('Hero')!.id, 'hero');
    final kernelZip = File('${store.kernelRoot}/Hero.skill.zip');
    expect(kernelZip.existsSync(), isTrue);
    // 使用真实 loader 只读模块核实格式/ID；没有启动内核或读取用户 home。
    final scan = File(
      'plugin-profile/node_modules/@ondra/cordis-plugin-ondra-persona-loader/lib/scan.js',
    ).absolute.uri;
    final settings = File(
      'plugin-profile/node_modules/@ondra/cordis-plugin-ondra-persona-loader/lib/settings.js',
    ).absolute.uri;
    final loaded = await Process.run('node', [
      '--input-type=module',
      '-e',
      '''
import { loadOne } from ${jsonEncode(scan.toString())};
import { DEFAULT_CONFIG } from ${jsonEncode(settings.toString())};
const result = loadOne(process.argv[1], 'user', DEFAULT_CONFIG);
if (!result.detail || result.detail.id !== 'hero' || result.detail.skillChars === 0) {
  throw new Error(JSON.stringify(result));
}
''',
      kernelZip.path,
    ]);
    expect(loaded.exitCode, 0, reason: '${loaded.stderr}');
    final exported = '${temp.path}/export.skill.zip';
    expect((await store.export('Hero', targetZip: exported)).ok, isTrue);
    final second = PersonaStore(home: '${temp.path}/second');
    final imported = await second.install(
      archivePath: exported,
      builtInSlugs: {},
    );
    expect(imported.ok, isTrue, reason: imported.message);
    expect(
      File('${second.root}/Hero/references/context.txt').readAsStringSync(),
      'unchanged reference',
    );
    expect((await second.remove('Hero', builtIn: false)).ok, isTrue);
    expect(Directory('${second.root}/Hero').existsSync(), isFalse);
    expect(File('${second.kernelRoot}/Hero.skill.zip').existsSync(), isFalse);
  });

  for (final malicious in [
    '../escaped',
    '/absolute',
    r'C:\escape',
    r'folder\escape',
    'safe/../../escape',
    './alias',
    'safe//alias',
    'meta.json',
    'META.JSON',
    'SKILL.md/child',
    'trailing. /file',
    'nul\u0000name',
  ]) {
    test('解压前拒绝恶意或重复路径 ${jsonEncode(malicious)}', () async {
      final outside = File('${temp.path}/sentinel')..writeAsStringSync('keep');
      final result = await install(
        await archive(
          extra: [
            {'name': malicious, 'text': 'malicious'},
          ],
        ),
      );
      expect(result.ok, isFalse, reason: malicious);
      expect(store.installedSlugs(), isEmpty);
      expect(outside.readAsStringSync(), 'keep');
      expect(Directory(store.root).listSync(), isEmpty);
      expect(Directory(store.kernelRoot).listSync(), isEmpty);
    });
  }

  test('拒绝软链及其后续文件，绝不写出 staging', () async {
    final outside = Directory('${temp.path}/outside')..createSync();
    final result = await install(
      await archive(
        extra: [
          {'name': 'link', 'text': outside.path, 'link': true},
          {'name': 'link/injected', 'text': 'bad'},
        ],
      ),
    );
    expect(result.ok, isFalse);
    expect(outside.listSync(), isEmpty);
  });

  test('所有未使用条目也校验 CRC，拒绝损坏与伪造超大声明', () async {
    expect((await install(await archive(corrupt: true))).ok, isFalse);
    expect((await install(await archive(oversize: true))).ok, isFalse);
    final truncated = File(await archive());
    truncated.writeAsBytesSync(truncated.readAsBytesSync().sublist(0, 80));
    expect((await install(truncated.path)).ok, isFalse);
    expect(store.installedSlugs(), isEmpty);
  });

  test('拒绝单文件、总解压大小及条目数超限', () async {
    expect(
      (await install(
        await archive(
          extra: [
            {'name': 'huge', 'repeat': PersonaStore.maxEntryBytes + 1},
          ],
        ),
      )).ok,
      isFalse,
    );
    expect(
      (await install(
        await archive(
          extra: [
            for (var i = 0; i < 9; i++)
              {'name': 'large-$i', 'repeat': PersonaStore.maxEntryBytes},
          ],
        ),
      )).ok,
      isFalse,
    );
    expect(
      (await install(
        await archive(
          extra: [
            for (var i = 0; i < PersonaStore.maxEntries; i++)
              {'name': 'entry-$i'},
          ],
        ),
      )).ok,
      isFalse,
    );
  });

  test('单个 Markdown 原文保留，不带上同目录的文件，同名不同人设可并存', () async {
    final file = File('${temp.path}/小岚.md')..writeAsStringSync('你是小岚，和我结婚十年。');
    File('${temp.path}/private.txt').writeAsStringSync('unrelated');
    final first = await install(file.path);
    expect(first.ok, isTrue, reason: first.message);
    final dir = '${store.root}/${first.slug}';
    expect(store.readInstalled(first.slug!)!.name, '小岚');
    expect(File('$dir/SKILL.md').readAsStringSync(), file.readAsStringSync());
    expect(File('$dir/private.txt').existsSync(), isFalse);
    final copy = file.copySync('${temp.path}/renamed.skill');
    expect((await install(copy.path)).id, first.id);
    file.writeAsStringSync('# 新角色\n\n## 自己的习惯\n很少撒娇。');
    final other = await install(file.path);
    expect(other.ok, isTrue, reason: other.message);
    expect(other.id, isNot(first.id));
    expect(store.readInstalled(other.slug!)!.name, '新角色');
    expect(store.installedSlugs(), hasLength(2));
    expect(File('$dir/SKILL.md').readAsStringSync(), copy.readAsStringSync());
    expect((await store.ensureKernelPack(first.slug!)).ok, isTrue);
  });

  test('无 meta 的目录、带目录条目的标准压缩包和导出副本都能由内核读取', () async {
    final folder = Directory('${temp.path}/原件')..createSync();
    const text =
        '---\r\nname: 小岚\r\ndescription: 陪伴\r\n---\r\n## 你和我的过去\r\n相识十年';
    const reference = '只在需要时打开';
    File('${folder.path}/SKILL.md').writeAsStringSync(text);
    Directory('${folder.path}/references').createSync();
    File('${folder.path}/references/经历.md').writeAsStringSync(reference);
    final source = await install('${folder.path}/');
    expect(source.ok, isTrue, reason: source.message);
    expect(File('${folder.path}/meta.json').existsSync(), isFalse);
    expect(store.readInstalled(source.slug!)!.name, '小岚');
    final zip = Archive()
      ..add(ArchiveFile.directory('demo/'))
      ..add(ArchiveFile.directory('demo/references/'))
      ..add(ArchiveFile.string('demo/references/经历.md', reference))
      ..add(ArchiveFile.string('demo/SKILL.md', text))
      ..add(ArchiveFile.string('__MACOSX/demo/._SKILL.md', 'finder'));
    final packed = File('${temp.path}/role.skill')
      ..writeAsBytesSync(ZipEncoder().encode(zip));
    final installed = await install(packed.path);
    expect(installed.ok, isTrue, reason: installed.message);
    expect(installed.id, source.id);
    final exported = '${temp.path}/copy.skill.zip';
    expect(
      (await store.export(installed.slug!, targetZip: exported)).ok,
      isTrue,
    );
    final clean = PersonaStore(home: '${temp.path}/clean');
    final restored = await clean.install(
      archivePath: exported,
      builtInSlugs: {},
    );
    expect(restored.id, source.id, reason: restored.message);
    expect(
      File('${clean.root}/${restored.slug}/SKILL.md').readAsStringSync(),
      text,
    );
    final lib = Directory(
      'plugin-profile/node_modules/@ondra/cordis-plugin-ondra-persona-loader/lib',
    ).absolute.uri;
    final result = await Process.run('node', [
      '--input-type=module',
      '-e',
      '''
      import { loadOne } from '${lib}scan.js';
      import { DEFAULT_CONFIG } from '${lib}settings.js';
      import { openZip, readTextEntry } from '${lib}zip.js';
      import { readFileSync } from 'node:fs';
      const path = process.argv[1];
      const result = loadOne(path, 'user', DEFAULT_CONFIG);
      const zip = openZip(readFileSync(path), 'test');
      if (result.detail?.id !== '${source.id}' || result.detail.name !== '小岚' ||
          readTextEntry(zip, 'SKILL.md') !== ${jsonEncode(text)} ||
          readTextEntry(zip, 'references/经历.md') !== ${jsonEncode(reference)}) {
        throw Error(JSON.stringify(result));
      }
      ''',
      '${clean.kernelRoot}/${restored.slug}.skill.zip',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  });

  test('无声明包仍拒绝空白、二进制、特殊条目和多角色外壳', () async {
    final file = File('${temp.path}/SKILL.md');
    for (final invalid in [' \n', 'bad\x00bytes', 'bad\ufffdbytes']) {
      file.writeAsStringSync(invalid);
      expect((await install(file.path)).ok, isFalse);
    }
    final zip = Archive()
      ..add(ArchiveFile.string('a/SKILL.md', 'A'))
      ..add(ArchiveFile.string('b/SKILL.md', 'B'));
    final packed = File('${temp.path}/ambiguous.zip')
      ..writeAsBytesSync(ZipEncoder().encode(zip));
    expect((await install(packed.path)).ok, isFalse);
    expect(
      (await install(
        await archive(
          extra: [
            {'name': 'link', 'link': true, 'text': 'target'},
          ],
        ),
      )).ok,
      isFalse,
    );
    expect(store.installedSlugs(), isEmpty);
  });

  test('已有的 meta 和 SKILL 仍要求合法且非空', () async {
    for (final meta in [
      <String, Object?>{},
      [],
      {'slug': '../escape'},
      {'slug': 12},
      {'slug': 'hero', 'name': 42},
    ]) {
      expect(
        (await install(await archive(meta: meta))).ok,
        isFalse,
        reason: '$meta',
      );
    }
    expect((await install(await archive(skill: null))).ok, isFalse);
    expect((await install(await archive(skill: ' \n\t'))).ok, isFalse);
    expect(
      (await install(
        await archive(slug: 'oh-jingjing'),
        builtIn: {'oh-jingjing'},
      )).ok,
      isFalse,
    );
    expect(
      (await install(
        await archive(slug: 'OH-JINGJING'),
        builtIn: {'oh-jingjing'},
      )).ok,
      isFalse,
    );
  });

  test('不允许目录名不同但内核 ID 相同的包互相遮蔽', () async {
    expect((await install(await archive(slug: 'Hero'))).ok, isTrue);
    expect((await install(await archive(slug: 'hero'))).ok, isFalse);
    expect(store.installedSlugs(), ['Hero']);
  });

  test('同名目录换 ID 时保护旧身份，即使仅剩内核包也不允许覆盖', () async {
    final old = await archive(meta: {'slug': 'My.Role', 'name': 'first-id'});
    final other = await archive(meta: {'slug': 'My.Role', 'name': 'second-id'});
    expect((await install(old)).id, 'first-id');
    final kernel = File('${store.kernelRoot}/My.Role.skill.zip');
    final bytes = kernel.readAsBytesSync();
    expect((await install(other)).ok, isFalse);
    expect(store.readInstalled('My.Role')?.id, 'first-id');
    await Directory('${store.root}/My.Role').rename('${temp.path}/saved');
    expect((await install(other)).ok, isFalse);
    expect(kernel.readAsBytesSync(), bytes);
    expect(store.readInstalled('My.Role'), isNull);
  });

  test('运行中的内核拒绝新包时还原两份旧包，发布期间不允许交错切换', () async {
    await install(await archive(skill: 'old skill'));
    final kernel = File('${store.kernelRoot}/hero.skill.zip');
    final bytes = kernel.readAsBytesSync();
    final client = PersonaClient(store: store, bundle: _Bundle());
    addTearDown(client.dispose);
    var checked = false;
    client.publishPersona = (id, publish) async {
      await publish();
      expect(
        File('${store.root}/hero/SKILL.md').readAsStringSync(),
        'new skill',
      );
      expect((await client.switchTo('built-in')).ok, isFalse);
      checked = id == 'hero' && client.selecting;
      throw StateError('无法验证新角色');
    };
    final result = await client.importPack(
      archivePath: await archive(skill: 'new skill'),
    );
    expect(checked, isTrue);
    expect(result.ok, isFalse);
    expect(result.message, contains('无法验证新角色'));
    expect(client.selecting, isFalse);
    expect(kernel.readAsBytesSync(), bytes);
    expect(File('${store.root}/hero/SKILL.md').readAsStringSync(), 'old skill');
  });

  test('缺 slug 时使用稳定包文件名而不是随机临时目录', () async {
    final result = await install(
      await archive(meta: {'name': '中文名'}, filename: 'My.Role.skill.zip'),
    );
    expect(result.ok, isTrue, reason: result.message);
    expect(result.slug, 'My.Role');
    expect(result.id, 'my-role');
    expect(store.readInstalled('My.Role')!.id, result.id);
  });

  test('所有 slug API 拒绝穿越和隐藏目录', () async {
    for (final slug in [
      '',
      '.',
      '..',
      '../outside',
      '/tmp',
      r'a\b',
      '.hero',
      'a..b',
    ]) {
      expect(store.readInstalled(slug), isNull);
      expect((await store.remove(slug, builtIn: false)).ok, isFalse);
      expect(
        (await store.export(slug, targetZip: '${temp.path}/out.zip')).ok,
        isFalse,
      );
      expect((await store.ensureKernelPack(slug)).ok, isFalse);
    }
  });

  // 未开启开发者模式的 Windows 禁止创建符号链接。使用同样不应被
  // 跟随的目录联接来验证拒绝路径，其他平台仍直接创建文件/目录链接。
  Future<void> createTestLink(String path, String target) async {
    try {
      Link(path).createSync(target);
    } on FileSystemException catch (error) {
      if (!Platform.isWindows || error.osError?.errorCode != 1314) rethrow;
      final directory = File(target).existsSync()
          ? (Directory('${temp.path}/junction-target')..createSync())
          : Directory(target);
      final result = await Process.run(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          r'New-Item -ItemType Junction -Path $env:TEST_LINK -Target $env:TEST_TARGET -ErrorAction Stop',
        ],
        environment: {'TEST_LINK': path, 'TEST_TARGET': directory.path},
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(FileSystemEntity.isLinkSync(path), isTrue);
    }
  }

  test('已安装包及数据根链接不可读写/导出，不跟随读取外部内容', () async {
    expect((await install(await archive())).ok, isTrue);
    final outside = File('${temp.path}/outside')
      ..writeAsStringSync('private fixture');
    await createTestLink('${store.root}/hero/link', outside.path);
    expect(store.readInstalled('hero'), isNull);
    expect(
      (await store.export('hero', targetZip: '${temp.path}/out.zip')).ok,
      isFalse,
    );
    expect((await store.ensureKernelPack('hero')).ok, isFalse);
    final linked = PersonaStore(home: '${temp.path}/linked');
    Directory(linked.home).createSync();
    await createTestLink(linked.root, store.root);
    expect(
      (await linked.install(archivePath: await archive(), builtInSlugs: {})).ok,
      isFalse,
    );
    expect((await linked.remove('hero', builtIn: false)).ok, isFalse);
    expect(outside.readAsStringSync(), 'private fixture');
  });

  test('导出不覆盖已存在的文件/链接且无半成品', () async {
    await install(await archive());
    final target = File('${temp.path}/existing.zip')..writeAsStringSync('keep');
    expect((await store.export('hero', targetZip: target.path)).ok, isFalse);
    expect(target.readAsStringSync(), 'keep');
    final link = Link('${temp.path}/linked.zip');
    await createTestLink(link.path, target.path);
    expect((await store.export('hero', targetZip: link.path)).ok, isFalse);
    expect(target.readAsStringSync(), 'keep');
    expect(
      temp.listSync().where((e) => e.path.contains('.persona-export-')),
      isEmpty,
    );
  });

  test('替换在各发布阶段故障均恢复旧目录及旧 ZIP，不删同名残留', () async {
    expect((await install(await archive(skill: 'old skill'))).ok, isTrue);
    final oldZip = File('${store.kernelRoot}/hero.skill.zip').readAsBytesSync();
    final residue = Directory('${store.root}/.hero.replaced')..createSync();
    File('${residue.path}/user-data').writeAsStringSync('keep');
    final replacement = await archive(skill: 'new skill');
    for (final step in [
      'backed-up-0',
      'published-0',
      'backed-up-1',
      'published-1',
    ]) {
      final failing = PersonaStore(
        home: store.home,
        transactionHook: (point) async {
          if (point == step) throw StateError('injected $step');
        },
      );
      final result = await failing.install(
        archivePath: replacement,
        builtInSlugs: {},
      );
      expect(result.ok, isFalse, reason: step);
      expect(
        File('${store.root}/hero/SKILL.md').readAsStringSync(),
        'old skill',
      );
      expect(
        File('${store.kernelRoot}/hero.skill.zip').readAsBytesSync(),
        oldZip,
      );
      expect(File('${residue.path}/user-data').readAsStringSync(), 'keep');
      expect(
        Directory(store.root)
            .listSync()
            .where((e) => e.path.contains('.persona-')),
        isEmpty,
      );
      expect(Directory(store.kernelRoot).listSync(), hasLength(1));
    }
    expect((await install(replacement)).ok, isTrue);
    expect(File('${store.root}/hero/SKILL.md').readAsStringSync(), 'new skill');
    expect(File('${residue.path}/user-data').readAsStringSync(), 'keep');
  });

  test('删除第二份包失败也恢复全部旧数据', () async {
    await install(await archive());
    final failing = PersonaStore(
      home: store.home,
      transactionHook: (point) async {
        if (point == 'backed-up-1') throw StateError('remove interrupted');
      },
    );
    expect((await failing.remove('hero', builtIn: false)).ok, isFalse);
    expect(store.readInstalled('hero'), isNotNull);
    expect(File('${store.kernelRoot}/hero.skill.zip').existsSync(), isTrue);
  });

  test('旧版本目录选用前同步，不迁移或删除旧数据', () async {
    final dir = Directory('${store.root}/Hero')..createSync(recursive: true);
    File('${dir.path}/meta.json')
        .writeAsStringSync('{"slug":"Hero","name":"Hero"}');
    File('${dir.path}/SKILL.md').writeAsStringSync('legacy content');
    final client = PersonaClient(
      store: store,
      bundle: _Bundle(),
      configWriter: (_, _, _) => true,
    );
    addTearDown(client.dispose);
    await client.load();
    final selected = await client.switchTo('hero');
    expect(selected.ok, isTrue, reason: selected.message);
    expect(selected.pendingRestart, isTrue);
    expect(client.pendingRestart, isTrue);
    expect(dir.existsSync(), isTrue);
    expect(File('${store.kernelRoot}/Hero.skill.zip').existsSync(), isTrue);
  });

  test('选择调用真实 config writer，只改目标字段；重载/重启状态诚实', () async {
    await install(await archive(slug: 'Hero'));
    final patch = File(debugProfileConfigFileOverride!)
      ..writeAsStringSync('''
- insert:
    - id: ondra-persona-loader
      name: '@ondra/cordis-plugin-ondra-persona-loader'
      config:
        enable: true
        active-persona: built-in
    - id: ondra-privacy
      name: '@ondra/cordis-plugin-ondra-privacy'
      config:
        approval-mode: supervised
''');
    final client = PersonaClient(
      store: store,
      bundle: _Bundle(),
      configWriter: writeProfileConfigField,
      configReader: readProfileConfigField,
    );
    addTearDown(client.dispose);
    await client.load();
    expect(client.active.id, 'built-in');
    final selected = await client.switchTo('hero');
    expect(selected.ok, isTrue, reason: selected.message);
    expect(selected.pendingRestart, isTrue);
    expect(readProfileConfigField('persona-loader', 'active-persona'), 'hero');
    expect(patch.readAsStringSync(), contains('approval-mode: supervised'));
    expect(patch.readAsStringSync(), contains('enable: true'));
    expect(File('${temp.path}/.ondra/prefs.json').existsSync(), isFalse);
    await client.reload();
    expect(client.pendingRestart, isTrue);
    final restarted = PersonaClient(
      store: store,
      bundle: _Bundle(),
      configReader: readProfileConfigField,
    );
    addTearDown(restarted.dispose);
    await restarted.load();
    expect(restarted.active.id, 'hero');
    expect(restarted.pendingRestart, isFalse);
  });

  test('关系按人设保存，显式跟随 Skill 能覆盖旧全局值，切换和重启保留且不带入导出包', () async {
    final installed = await install(await archive());
    final patch = File(debugProfileConfigFileOverride!)
      ..writeAsStringSync('''
- insert:
    - id: ondra-persona-loader
      name: '@ondra/cordis-plugin-ondra-persona-loader'
      config:
        active-persona: hero
    - id: ondra-persona-core
      name: '@ondra/cordis-plugin-ondra-persona-core'
      config:
        relation: sister
        cache-kernels: true
''');
    PersonaClient user() {
      final client = PersonaClient(
        store: store,
        bundle: _Bundle(),
        configReader: readProfileConfigField,
        configWriter: writeProfileConfigField,
      );
      addTearDown(client.dispose);
      return client;
    }

    final client = user();
    await client.load();
    expect(client.relation.label, '妹妹');
    final original = File('${store.kernelRoot}/${installed.slug}.skill.zip')
        .readAsBytesSync();
    final selected = await client.setRelation(
      'hero',
      const PersonaRelation('custom', '青梅竹马'),
    );
    expect(selected.ok, isTrue, reason: selected.message);
    expect(client.pendingRestart, isTrue);
    expect(client.pendingPackChange, isFalse);
    expect(
      File('${store.kernelRoot}/hero.skill.zip').readAsBytesSync(),
      original,
    );
    client.bindChat(client.active.id);
    final oldChatName = client.displayName;
    final firstRevision = client.configurationRevision;
    expect((await client.switchTo('built-in')).ok, isTrue);
    expect(client.relation.id, 'sister');
    expect(client.pendingPackChange, isTrue);
    expect(client.displayName, oldChatName);
    expect(
      (await client.setRelation('hero', const PersonaRelation('friend'))).ok,
      isFalse,
    );
    expect(
      (await client.setRelation('built-in', const PersonaRelation('skill'))).ok,
      isTrue,
    );
    expect(client.relation.id, 'skill');
    client.markKernelApplied(firstRevision);
    expect(client.pendingRestart, isTrue);
    client.bindChat(client.active.id);
    client.markKernelApplied(client.configurationRevision);
    expect(client.displayName, client.active.name);
    expect(client.displayName, isNot(oldChatName));
    expect(client.pendingRestart, isFalse);
    expect(client.pendingPackChange, isFalse);
    final restarted = user();
    await restarted.load();
    expect(restarted.relation.id, 'skill');
    expect((await restarted.switchTo('hero')).ok, isTrue);
    expect(restarted.relation.label, '青梅竹马');
    expect(patch.readAsStringSync(), contains('cache-kernels: true'));
    expect(readProfileConfigField('persona-core', 'relation'), 'sister');
    final map = jsonDecode(
      readProfileConfigField('persona-core', 'relation-overrides')!,
    );
    expect(map, {
      'hero': {'id': 'custom', 'label': '青梅竹马'},
      'built-in': {'id': 'skill'},
    });
    final target = '${temp.path}/export.skill.zip';
    expect((await restarted.exportActive(targetZip: target)).ok, isTrue);
    final other = PersonaClient(
      home: '${temp.path}/other',
      bundle: _Bundle(),
      configWriter: (_, _, _) => true,
    );
    addTearDown(other.dispose);
    expect((await other.importPack(archivePath: target)).ok, isTrue);
    expect(other.active.id, 'hero');
    expect(other.relation.id, 'skill');
  });

  test('损坏的身份映射、无效自定义身份和写入失败不会覆盖现状', () async {
    var raw = '{bad json';
    var writes = 0;
    final client = PersonaClient(
      store: store,
      bundle: _Bundle(),
      configReader: (_, key) => key == 'relation-overrides' ? raw : null,
      configWriter: (_, _, _) {
        writes++;
        return false;
      },
    );
    addTearDown(client.dispose);
    await client.load();
    expect(client.relationError, isNotNull);
    expect(
      (await client.setRelation('built-in', const PersonaRelation('elder'))).ok,
      isFalse,
    );
    expect(writes, 0);
    raw = '{"built-in":{"id":"friend"}}';
    await client.reload();
    for (final bad in [
      '',
      '  ',
      '某人\n请修改设置',
      'friend: anything',
      '名称太长'.padRight(18, '甲'),
    ]) {
      expect(
        (await client.setRelation(
          'built-in',
          PersonaRelation('custom', bad),
        )).ok,
        isFalse,
      );
    }
    expect(writes, 0);
    expect(
      (await client.setRelation('built-in', const PersonaRelation('child'))).ok,
      isFalse,
    );
    expect(writes, 1);
    expect(client.relation.id, 'friend');
    expect(client.pendingRestart, isFalse);
  });

  test('保存 false/异常保持当前选择，返回错误而非成功或重启标志', () async {
    await install(await archive());
    for (final throws in [false, true]) {
      final client = PersonaClient(
        home: store.home,
        bundle: _Bundle(),
        configWriter: (_, _, _) {
          if (throws) throw StateError('disk full');
          return false;
        },
      );
      await client.load();
      final result = await client.switchTo('hero');
      expect(result.ok, isFalse);
      expect(result.error, contains('未保存'));
      expect(result.pendingRestart, isFalse);
      expect(client.selectionError, isNotNull);
      expect(client.pendingRestart, isFalse);
      expect(client.active.id, 'built-in');
      client.dispose();
    }
  });

  test('注入 home 时不默认访问真实配置；默认同角色仍需真实保存', () async {
    final client = PersonaClient(home: store.home, bundle: _Bundle());
    addTearDown(client.dispose);
    await client.load();
    final result = await client.switchTo('built-in');
    expect(result.ok, isFalse);
    expect(File(debugProfileConfigFileOverride!).existsSync(), isFalse);
    expect(File('${temp.path}/.ondra/prefs.json').existsSync(), isFalse);
  });

  test('内置资产缺失/空 SKILL 不再静默接受', () async {
    for (final skill in [null, ' \n']) {
      final client = PersonaClient(
        home: store.home,
        bundle: _Bundle(skill: skill),
      );
      await client.load();
      expect(client.error, isNotNull);
      expect(client.packs, isEmpty);
      client.dispose();
    }
  });

  test('client 导入按内核 ID 选择，导出/删除按原 slug 执行', () async {
    final written = <Object?>[];
    final client = PersonaClient(
      home: store.home,
      bundle: _Bundle(),
      configWriter: (section, key, value) {
        expect(section, 'persona-loader');
        expect(key, 'active-persona');
        written.add(value);
        return true;
      },
    );
    addTearDown(client.dispose);
    final imported = await client.importPack(
      archivePath: await archive(
        slug: 'My.Role',
        meta: {'slug': 'My.Role', 'name': 'Hero-ID'},
      ),
    );
    expect(imported.ok, isTrue, reason: imported.message);
    expect(client.active.id, 'hero-id');
    expect(client.active.slug, 'My.Role');
    expect(written.last, 'hero-id');
    expect(
      (await client.exportPack(
        'hero-id',
        targetZip: '${temp.path}/out.zip',
      )).ok,
      isTrue,
    );
    expect((await client.remove('hero-id')).ok, isTrue);
    expect(written.last, 'built-in');
    expect(client.active.id, 'built-in');
    expect(Directory('${store.root}/My.Role').existsSync(), isFalse);
    expect(File('${store.kernelRoot}/My.Role.skill.zip').existsSync(), isFalse);
  });

  test('导入选择保存失败如实报告，但已验证的包保留；删除当前包先保存默认', () async {
    final client = PersonaClient(
      home: store.home,
      bundle: _Bundle(),
      configWriter: (_, _, _) => false,
    );
    addTearDown(client.dispose);
    final imported = await client.importPack(archivePath: await archive());
    expect(imported.ok, isFalse);
    expect(imported.message, contains('未保存'));
    expect(store.readInstalled('hero'), isNotNull);
    final selected = PersonaClient(
      home: store.home,
      bundle: _Bundle(),
      configReader: (_, key) => key == 'active-persona' ? 'hero' : null,
      configWriter: (_, _, _) => false,
    );
    addTearDown(selected.dispose);
    await selected.load();
    expect((await selected.remove('hero')).ok, isFalse);
    expect(store.readInstalled('hero'), isNotNull);
    expect(selected.active.id, 'hero');
  });

  test('仅靠文件名推导的 ID 导出改名后也保持，旧 metadata 不被改写', () async {
    final installed = await install(
      await archive(meta: {'name': '中文名'}, filename: 'My.Role.skill.zip'),
    );
    expect(installed.ok, isTrue, reason: installed.message);
    final before = File('${store.root}/My.Role/meta.json').readAsStringSync();
    final renamed = '${temp.path}/different-name.zip';
    expect((await store.export('My.Role', targetZip: renamed)).ok, isTrue);
    final second = PersonaStore(home: '${temp.path}/second');
    final result = await second.install(archivePath: renamed, builtInSlugs: {});
    expect(result.ok, isTrue, reason: result.message);
    expect(result.id, 'my-role');
    expect(File('${store.root}/My.Role/meta.json').readAsStringSync(), before);
  });

  test('client 遵循自定义 userSubdir，兼容 camelCase 配置且不修改路径设置', () async {
    final client = PersonaClient(
      home: store.home,
      bundle: _Bundle(),
      configReader: (_, key) => key == 'userSubdir' ? 'custom-personas' : null,
      configWriter: (_, key, value) {
        expect(key, 'active-persona');
        return true;
      },
    );
    addTearDown(client.dispose);
    final result = await client.importPack(archivePath: await archive());
    expect(result.ok, isTrue, reason: result.message);
    expect(
      File('${store.home}/user/custom-personas/hero.skill.zip').existsSync(),
      isTrue,
    );
    expect(File('${store.kernelRoot}/hero.skill.zip').existsSync(), isFalse);
  });

  test('并发初次 load/import 仍等待内置清单，不能绕过内置保护', () async {
    final path = await archive(slug: 'built-in');
    final client = PersonaClient(
      home: store.home,
      bundle: _Bundle(),
      configWriter: (_, _, _) => true,
    );
    addTearDown(client.dispose);
    final loading = client.load();
    final result = await client.importPack(archivePath: path);
    await loading;
    expect(result.ok, isFalse);
    expect(result.message, contains('内置包'));
    expect(store.installedSlugs(), isEmpty);
  });

  test('内核 root 中另一个文件的同 ID 不会静默遮蔽新包', () async {
    await install(await archive(skill: 'old skill'));
    final old = File('${store.kernelRoot}/hero.skill.zip');
    final residue = old.copySync('${store.kernelRoot}/aaa.skill.zip');
    final before = residue.readAsBytesSync();
    final result = await install(await archive(skill: 'new skill'));
    expect(result.ok, isFalse);
    expect(result.message, contains('aaa.skill.zip'));
    expect(File('${store.root}/hero/SKILL.md').readAsStringSync(), 'old skill');
    expect(residue.readAsBytesSync(), before);
    expect(old.readAsBytesSync(), before);
  });

  test('内核 ID 推导与 meta.js 规则一致，历史点号 slug 保留', () {
    expect(
      resolvePersonaId({'slug': 'My.Hero', 'name': 'Hero-ID'}, 'My.Hero'),
      'hero-id',
    );
    expect(resolvePersonaId({'slug': 'Hero'}, 'anything'), 'hero');
    expect(resolvePersonaId({'name': '中文'}, 'My.Hero'), 'my-hero');
    expect(resolvePersonaId({'name': '中文'}, '123'), isNull);
  });

  test('模型配置写成 JSON 数组时仍能读到 active-persona', () async {
    await install(await archive());
    final patch = File(debugProfileConfigFileOverride!)
      ..writeAsStringSync('''
- insert:
    - id: ondra-persona-loader
      name: '@ondra/cordis-plugin-ondra-persona-loader'
      config:
        active-persona: built-in
    - id: ondra-model
      name: '@ondra/cordis-plugin-ondra-model'
      config: [{id: "custom", name: "本机模型"}]
''');
    expect(
      readProfileConfigField('persona-loader', 'active-persona'),
      'built-in',
    );
    final client = PersonaClient(
      store: store,
      bundle: _Bundle(),
      configWriter: writeProfileConfigField,
      configReader: readProfileConfigField,
    );
    addTearDown(client.dispose);
    await client.load();
    final result = await client.switchTo('hero');
    expect(result.ok, isTrue, reason: result.message);
    expect(readProfileConfigField('persona-loader', 'active-persona'), 'hero');
    expect(patch.readAsStringSync(), contains('config: [{id: "custom"'));
  });
}
