import 'dart:convert';
import 'dart:io';

import 'plugin_layers.dart';
import 'profile_plugins.dart';
import '../../../../../app/home_dir.dart';
import '../../../../../app/bundled_runtime.dart';
import '../../../../../app/profile_yaml.dart';

export '../../../../../app/profile_yaml.dart' show appendBundledPluginEntries;

const String _profile = 'ondra';

File _patchFile() => File(
  debugProfileFileOverride ??
      '${Platform.environment['ONDRA_DSH_HOME'] ?? '$ondraUserHome/.ondra/dsh'}/profiles/$_profile/cordis.patch.yml',
);

/// 仅测试用，所有写测试必须指到隔离目录。
String? debugProfileFileOverride;

// 每行连原有缩进/注释一起封装，恢复时只去这一层。不能把人的注释当作开关。
Future<List<ProfilePluginEntry>> readProfilePlugins() async {
  final file = _patchFile();
  if (!file.existsSync()) return const [];
  final document = ProfilePatchDocument(await file.readAsString());
  // 后续层可以关掉这一层启用的条目；不折叠就会把「被关掉」报成「启用」。
  final finalEnabled = _finalEnabledByLayer(file.parent);
  final policy = _securityOverrides();
  final out = <ProfilePluginEntry>[];
  for (final entry in document.entries) {
    final meta = await _packageMeta(file.parent.path, entry.package);
    out.add(
      ProfilePluginEntry(
        id: entry.id,
        package: entry.package,
        version: meta.$1,
        desc: meta.$2,
        dependencies: List.unmodifiable({
          for (final parent in entry.parents) ...parent.dependencies,
          ...entry.dependencies,
        }),
        enabled: policy[entry.id] ?? finalEnabled[entry.id] ?? entry.enabled,
        runtime: policy[entry.id] == false ? PluginRuntimeState.policyBlocked : PluginRuntimeState.unknown,
        blockedReason: policy.containsKey(entry.id) ? '由随包安全策略管理' : entry.blockedReason,
      ),
    );
  }
  return out;
}

/// 按内核的装载顺序列出所有 patch 层（W25）。
///
/// 顺序来自 `dsh-app-boot` 的装配逻辑：`cordis.yml` 基座 → `package.json` 里
/// `dsh.profile.bundles` 指向的每个 bundle 自带 patch → profile 根
/// `cordis.patch.yml` → 同目录下其它 `*.patch.yml`（`--patch` 叠加）。
///
/// 读不到的层**如实列进 missing**，不假装它不存在：少读一层就会把「后面被关掉」
/// 的项报成「启用」，那正是台账里那个自相矛盾的数字。
List<File> _layerFiles(Directory profile) {
  final sep = Platform.pathSeparator;
  final files = <File>[];
  final base = File('${profile.path}${sep}cordis.yml');
  if (base.existsSync()) files.add(base);
  try {
    final manifest = jsonDecode(
      File('${profile.path}${sep}package.json').readAsStringSync(),
    );
    if (manifest is Map) {
      final dsh = manifest['dsh'];
      final profileSection = dsh is Map ? dsh['profile'] : null;
      final bundles = profileSection is Map ? profileSection['bundles'] : null;
      if (bundles is List) {
        for (final bundle in bundles) {
          if (bundle is! String) continue;
          final patch = File(
            '${profile.path}${sep}node_modules$sep$bundle'
            '${sep}cordis.patch.yml',
          );
          if (patch.existsSync()) files.add(patch);
        }
      }
    }
  } catch (_) {}
  final root = File('${profile.path}${sep}cordis.patch.yml');
  if (root.existsSync()) files.add(root);
  try {
    final overlays = profile
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.patch.yml'))
        .where((f) => !f.path.endsWith('${sep}cordis.patch.yml'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    files.addAll(overlays);
  } catch (_) {}
  return files;
}

/// 折叠各层的覆盖，得到最终的启停（W25）。
Map<String, bool> _finalEnabledByLayer(Directory profile) {
  final layers = <PluginLayerOverrides>[];
  for (final file in _layerFiles(profile)) {
    try {
      layers.add(
        parseLayerOverrides(file.readAsStringSync(), layer: file.path),
      );
    } catch (_) {
      // 单层读不出来就跳过这一层：少一层覆盖总比整页显示不出来好，
      // 但它的影响是「可能把关闭报成启用」——所以缺失层要能被看见。
    }
  }
  return foldLayerOverrides(layers);
}

Map<String, bool> _securityOverrides() {
  final path = ondraBundledRuntime?.securityPatchPath;
  if (path == null || !File(path).existsSync()) return const {};
  return foldLayerOverrides([parseLayerOverrides(File(path).readAsStringSync(), layer: path)]);
}

Future<String?> readBundledKernelVersion() async {
  final entry = ondraBundledRuntime?.dshEntry;
  if (entry == null) return null;
  try {
    final path = File(entry).parent.parent.path;
    final manifest = jsonDecode(await File('$path/package.json').readAsString());
    return manifest['version'] as String?;
  } on Object { return null; }
}

Future<(String, String)> _packageMeta(String root, String package) async {
  // 不允许装配内容通过包名跳出 node_modules。
  if (!RegExp(r'^(?:@[\w.-]+/)?[\w.-]+$').hasMatch(package) ||
      package == '.' ||
      package == '..') {
    return ('-', '');
  }
  final file = File('$root/node_modules/$package/package.json');
  try {
    final json = jsonDecode(await file.readAsString());
    if (json is! Map) return ('-', '');
    final version = (json['version'] as String?)?.trim();
    final desc = (json['description'] as String?)?.trim();
    return ((version?.isEmpty ?? true) ? '-' : version!, desc ?? '');
  } catch (_) {
    return ('-', '');
  }
}

// 串行化本模块的写入，避免两个开关同时覆盖。设置页/外部编辑另做内容比对。
Future<void> _pendingWrite = Future.value();
Future<ProfilePluginWriteResult> updateProfilePluginEnabled(
  String id,
  bool enabled,
) {
  final file = _patchFile();
  final result = _pendingWrite.then((_) => _update(file, id, enabled));
  _pendingWrite = result.then((_) {});
  return result;
}

Future<ProfilePluginWriteResult> _update(
  File file,
  String id,
  bool enabled,
) async {
  Directory? scratch;
  try {
    final source = await file.readAsString();
    final doc = ProfilePatchDocument(source);
    final matches = doc.entries.where((e) => e.id == id);
    if (matches.isEmpty) return ProfilePluginWriteResult.failure('未找到插件：$id');
    final entry = matches.single;
    if (_securityOverrides().containsKey(id)) {
      return ProfilePluginWriteResult.failure('$id：由随包安全策略管理');
    }
    if (entry.blockedReason != null) {
      return ProfilePluginWriteResult.failure('$id：${entry.blockedReason}');
    }
    if (entry.enabled == enabled) {
      return const ProfilePluginWriteResult.success();
    }
    if (!enabled) {
      final dependents = doc.entries
          .where(
            (other) =>
                other.enabled &&
                other.id != id &&
                other.dependencies.any(entry.serviceNames.contains),
          )
          .map((e) => e.id)
          .toList();
      if (dependents.isNotEmpty) {
        return ProfilePluginWriteResult.blocked(
          '拒绝关闭 $id：已启用的 ${dependents.join('、')} 依赖它，请先关闭下游插件',
          id, enabled, dependents,
        );
      }
    } else {
      final dependencies = {
        ...entry.dependencies,
        for (final parent in entry.parents) ...parent.dependencies,
      };
      final missing = doc.entries
          .where(
            (other) =>
                !other.enabled && other.serviceNames.any(dependencies.contains),
          )
          .map((e) => e.id)
          .toList();
      if (missing.isNotEmpty) {
        return ProfilePluginWriteResult.blocked(
          '拒绝启用 $id：请先启用依赖 ${missing.join('、')}',
          id, enabled, missing,
        );
      }
    }
    final next = doc.toggle(entry, enabled);
    ProfilePatchDocument(next); // 写前验证逻辑树仍可读取，不留下孤儿字段。
    final backup = File('${file.path}.bak');
    if (!backup.existsSync()) await backup.writeAsString(source, flush: true);
    scratch = await file.parent.createTemp('.ondra-plugin-write-');
    final tmp = File('${scratch.path}/patch');
    await tmp.writeAsString(next, flush: true);
    // 最后一段同步执行，避免本进程设置页在检查与 rename 之间插入写操作。
    if (file.readAsStringSync() != source) {
      return const ProfilePluginWriteResult.failure('装配层已被其他操作修改，请刷新后重试');
    }
    tmp.renameSync(file.path);
    return const ProfilePluginWriteResult.success();
  } catch (e) {
    return ProfilePluginWriteResult.failure('装配层保存失败：$e');
  } finally {
    try {
      scratch?.deleteSync(recursive: true);
    } catch (_) {
      // 目标已经原子提交；临时目录清理失败不能把成功报告成失败。
    }
  }
}
