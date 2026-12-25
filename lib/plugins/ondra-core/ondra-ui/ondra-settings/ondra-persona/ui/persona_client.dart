import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:material_ui/material_ui.dart' show ChangeNotifier;

import '../../ui/profile_config.dart';
import '../../../contracts/persona_model.dart';
import 'persona_store.dart';

typedef PersonaConfigWriter = FutureOr<bool> Function(
  String section,
  String key,
  Object? value,
);
typedef PersonaConfigReader = String? Function(String section, String key);

/// Called only after the package is installed. The runtime verifies its
/// identity before persisting the choice and publishing a new foreground.
typedef ActivateChat = Future<void> Function(
  String id,
  Future<void> Function() save,
);

/// Desktop activation is transactional. Other hosts retain the restart path.
class PersonaClient extends ChangeNotifier {
  PersonaClient({
    this.indexPath = 'assets/personas/index.json',
    String? home,
    PersonaStore? store,
    AssetBundle? bundle,
    PersonaConfigWriter? configWriter,
    PersonaConfigReader? configReader,
  }) : _bundle = bundle ?? rootBundle,
       _readConfig =
           configReader ??
           (home != null || store != null ? _noRead : readProfileConfigField),
       _writeConfig =
           configWriter ??
           (home != null || store != null ? _noWrite : writeProfileConfigField),
       _injectedStore = store != null,
       _store =
           store ??
           PersonaStore(
             home: home,
             userSubdir: _configuredUserSubdir(
               configReader ??
                   (home != null ? _noRead : readProfileConfigField),
             ),
           );

  // 注入包 home/store 时，默认禁止读写真实 profile/prefs；测试可再注入 writer。
  static String _configuredUserSubdir(PersonaConfigReader reader) {
    // profile 同时接受旧 camelCase 与段字段 kebab-case，空值遵循 loader 默认。
    final value =
        (reader('persona-loader', 'user-subdir') ??
                reader('persona-loader', 'userSubdir'))
            ?.trim();
    return value == null || value.isEmpty ? 'personas' : value;
  }

  static String? _noRead(String section, String key) => null;
  static bool _noWrite(String section, String key, Object? value) => false;

  final String indexPath;
  final bool _injectedStore;
  PersonaStore _store;
  final AssetBundle _bundle;
  final PersonaConfigWriter _writeConfig;
  final PersonaConfigReader _readConfig;
  List<OndraPersona> _installed = const [];
  List<OndraPersona> _packs = const [];
  String? _activeId;
  bool _loading = false;
  Future<void>? _loadFuture;
  bool _selecting = false;
  bool _pendingRestart = false;
  bool _packChanged = false;
  int _revision = 0;
  Map<String, dynamic> _relations = const {};
  String? _legacyRelation;
  String? _relationError;
  String? _error;
  PersonaSelectionResult? _selectionStatus;
  ActivateChat? activateChat;
  PublishPersona? publishPersona;
  Future<void> Function(String id)? retireChat;
  bool get supportsHotSwitch => activateChat != null;
  int _generation = 0;
  int get generation => _generation;
  String? _selectingId;
  String? get selectingId => _selectingId;

  /// Older backups may contain more roles than this desktop can schedule.
  /// The full catalog stays available for export, without opening those chats.
  List<OndraPersona> get installed => _installed;
  List<OndraPersona> get packs => _packs;
  Iterable<OndraPersona> get deferred =>
      _installed.where((pack) => !_packs.contains(pack));
  int? get roleLimit => PersonaStore.roleLimit;
  bool get full => roleLimit != null && _packs.length >= roleLimit!;
  bool get loading => _loading;
  bool get selecting => _selecting;
  String? get error => _error ?? selectionError;
  bool get pendingRestart => _pendingRestart;
  bool get pendingPackChange => _packChanged;
  int get configurationRevision => _revision;
  String? get relationError => _relationError;
  PersonaRelation get relation =>
      PersonaRelation.fromConfig(_relations[active.id], _legacyRelation);

  void _markChanged({required bool pack}) {
    _revision++;
    _pendingRestart = true;
    _packChanged = _packChanged || pack;
  }

  /// 仅当重启期间没有新的保存，才能撤下待重载提示。
  void markKernelApplied(int revision) {
    if (revision != _revision || !_pendingRestart) return;
    _pendingRestart = false;
    _packChanged = false;
    if (_selectionStatus?.ok == true) _selectionStatus = null;
    notifyListeners();
  }

  Map<String, dynamic> _readRelations() {
    final raw =
        _readConfig('persona-core', 'relation-overrides') ??
        _readConfig('persona-core', 'relationOverrides');
    if (raw == null || raw.trim().isEmpty) return {};
    final map = jsonDecode(raw);
    if (map is! Map<String, dynamic>) {
      throw const FormatException('关系配置应为按角色保存的对象。');
    }
    return map;
  }

  PersonaSelectionResult? get selectionStatus => _selectionStatus;
  String? get selectionError => _selectionStatus?.error;

  OndraPersona get active {
    for (final p in _packs) {
      if (p.id == _activeId) return p;
    }
    return _packs.isEmpty ? OndraPersona.unknown : _packs.first;
  }

  // 人设设置展示下一次启动的选择，聊天栏始终显示当前气泡的主人。
  OndraPersona? _chatPersona;
  OndraPersona get chatPersona => _chatPersona ?? active;
  String get displayName => chatPersona.name;

  // Keep the selected role and existing slots on refresh. The order of files
  // in a restored catalog must never displace a live conversation.
  void _admit({String? preferred}) {
    final limit = roleLimit;
    if (limit == null || _installed.length <= limit) {
      _packs = _installed;
      return;
    }
    final ids = _installed.map((p) => p.id).toSet();
    final keep = {
      if (preferred != null && ids.contains(preferred)) preferred,
      if (_activeId != null && ids.contains(_activeId)) _activeId!,
      for (final pack in _packs)
        if (ids.contains(pack.id)) pack.id,
      ...ids,
    }.take(limit).toSet();
    _packs = List.unmodifiable(_installed.where((p) => keep.contains(p.id)));
  }

  String desktopStartId(String? previous) {
    if (previous == null || !_installed.any((p) => p.id == previous)) {
      return active.id;
    }
    _admit(preferred: previous);
    return previous;
  }

  void bindChat(String? personaId, {bool identifyUnlisted = false}) {
    var owner = _packs.where((p) => p.id == personaId).firstOrNull;
    // 内核可以有只安装了 ZIP 的角色。核对身份前也不能让它借用别人的头像和草稿。
    if (owner == null && personaId != null && identifyUnlisted) {
      owner = OndraPersona(
        id: personaId,
        name: personaId,
        displayName: personaId,
        version: '-',
        tagline: '',
        traits: const [],
        triggers: const [],
        assetDir: '',
        builtIn: false,
      );
    }
    if (supportsHotSwitch && owner != null) _activeId = owner.id;
    if (identical(_chatPersona, owner)) return;
    _chatPersona = owner;
    notifyListeners();
  }

  Future<void> load() =>
      _loadFuture ??= Future<void>.microtask(_load)
          .whenComplete(() => _loadFuture = null);

  /// 维护会替换 profile 和包目录，不能沿用普通刷新时保留的本地选择。
  Future<void> reloadAfterMaintenance() async {
    await _loadFuture;
    if (!_injectedStore) {
      final subdir = _configuredUserSubdir(_readConfig);
      if (subdir != _store.userSubdir) {
        _store = PersonaStore(home: _store.home, userSubdir: subdir);
      }
    }
    _installed = _packs = const [];
    _activeId = null;
    // 聊天标题和头像继续跟随旧会话，直到恢复历史后由 bindChat 切换。
    _selectionStatus = null;
    await load();
    if (_error != null) throw StateError('无法重新读取角色资料：$_error');
  }

  Future<void> _load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final packs = await _readAll();
      final remembered =
          _readConfig('persona-loader', 'active-persona') ??
          _readConfig('persona-loader', 'activePersona');
      _legacyRelation = _readConfig('persona-core', 'relation');
      try {
        _relations = _readRelations();
        _relationError = null;
      } on FormatException {
        _relations = const {};
        _relationError = '已有关系配置格式异常，原配置已保留。';
      }
      final wanted = _activeId ?? remembered;
      _installed = List.unmodifiable(packs);
      _activeId =
          _idFor(packs, wanted) ??
          await _defaultId(packs) ??
          (packs.isEmpty ? null : packs.first.id);
      _admit();
    } catch (e) {
      _error = '$e';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// 只重读本地投影，不代表运行中的内核已经重载包。
  Future<void> reload() => load();

  /// 保存失败时保留原选择。运行中的旧会话和新会话拥有各自的内核绑定。
  Future<PersonaSelectionResult> switchTo(String id) async {
    if (_selecting) return _selectionFailure('另一个人设选择正在保存。');
    return _duringSelection(() => _select(id, installed: false));
  }

  Future<T> _duringSelection<T>(Future<T> Function() task) async {
    _selecting = true;
    try {
      return await task();
    } finally {
      _selecting = false;
      _selectingId = null;
      notifyListeners();
    }
  }

  Future<PersonaSelectionResult> _select(
    String id, {
    required bool installed,
  }) async {
    final matches = _packs.where((p) => p.id == id);
    if (matches.isEmpty && deferred.any((p) => p.id == id)) {
      return _selectionFailure('角色数量已达上限，腾出名额后可切换。');
    }
    if (matches.isEmpty) return _selectionFailure('没有这个人设包。');
    final target = matches.first;
    _selectingId = id;
    notifyListeners();
    try {
      if (!target.builtIn && !installed) {
        final synced = await _store.ensureKernelPack(target.slug);
        if (!synced.ok) return _selectionFailure(synced.message);
        if (synced.id != id) return _selectionFailure('包的内核 ID 已改变，请重新加载后选择。');
      }
      Future<void> save() async {
        if (!_packs.any((p) => p.id == id) ||
            !await _writeConfig('persona-loader', 'active-persona', id)) {
          throw StateError('无法写入内核 profile 配置。');
        }
        _activeId = id;
      }

      final activate = activateChat;
      if (activate != null) {
        await activate(id, save);
        _chatPersona = target;
        _generation++;
        _revision++;
        _packChanged = false;
        _selectionStatus = PersonaSelectionResult(
          ok: true,
          message: '已切换到${target.displayName}',
        );
        return _selectionStatus!;
      }
      await save();
      _markChanged(pack: true);
      _selectionStatus = const PersonaSelectionResult(
        ok: true,
        pendingRestart: true,
        message: '人设选择已保存，重启内核后生效。',
      );
      return _selectionStatus!;
    } catch (e) {
      final reason = e is StateError ? e.message : e;
      return _selectionFailure('人设选择未保存，原会话已保留。$reason');
    }
  }

  Future<PersonaSelectionResult> setRelation(
    String personaId,
    PersonaRelation choice,
  ) async {
    PersonaSelectionResult failure(String message) =>
        PersonaSelectionResult(ok: false, message: message);
    if (_selecting || _loading || _packs.isEmpty || personaId != active.id) {
      return failure('当前人设已变化或正在保存，请重新选择。');
    }
    if (!choice.valid) return failure('请输入 1 到 16 个字的关系名称，只写身份。');
    _selecting = true;
    notifyListeners();
    try {
      // 保存前重读，其他角色的配置和旧全局值原样保留。明确选择 skill
      // 也要落盘，才能覆盖旧 profile 里显式填写的全局关系。
      final next = _readRelations();
      next[personaId] = choice.toJson();
      if (!await _writeConfig(
        'persona-core',
        'relation-overrides',
        jsonEncode(next),
      )) {
        return failure('关系身份未保存，请检查内核配置。');
      }
      _relations = next;
      _relationError = null;
      _markChanged(pack: false);
      return const PersonaSelectionResult(
        ok: true,
        pendingRestart: true,
        message: '关系身份已保存，重连内核后生效。',
      );
    } on FormatException {
      return failure('已有关系配置格式异常，未覆盖原配置。');
    } catch (error) {
      return failure('关系身份未保存：$error');
    } finally {
      _selecting = false;
      notifyListeners();
    }
  }

  PersonaSelectionResult _selectionFailure(String message) {
    final result = PersonaSelectionResult(ok: false, message: message);
    _selectionStatus = result;
    notifyListeners();
    return result;
  }

  Future<PersonaSelectionResult> resetToDefault() async {
    final id = await _defaultId(_packs);
    return switchTo(id ?? (_packs.isEmpty ? '' : _packs.first.id));
  }

  Future<PersonaIoResult> importPack({required String archivePath}) async {
    if (_selecting) return const PersonaIoResult(ok: false, message: '正在切换角色。');
    return _duringSelection(() => _installAndSelect(archivePath));
  }

  Future<PersonaIoResult> _installAndSelect(String archivePath) async {
    // 必须先知道资产 ID，不能因尚未 load 就让用户 ZIP 覆盖内置包。
    await load();
    if (_error != null) return PersonaIoResult(ok: false, message: _error!);
    final protected = {
      for (final p in _installed.where((p) => p.builtIn)) ...[p.slug, p.id],
    };
    final result = await _store.install(
      archivePath: archivePath,
      builtInSlugs: protected,
      publishPersona: (id, publish) async {
        // 等待写锁时其他窗口可能刚好占用最后一个名额。以锁内的清单为准。
        if (roleLimit case final limit?) {
          await load();
          if (_error != null) throw FormatException(_error!);
          if (full && !_packs.any((p) => p.id == id)) {
            throw FormatException('最多启用 $limit 个角色。可更新已有角色，或先移除一个人设包。');
          }
        }
        final update = publishPersona;
        if (update == null) return publish();
        return update(id, publish);
      },
    );
    if (!result.ok) return PersonaIoResult(ok: false, message: result.message);
    await load();
    if (_error != null) {
      return PersonaIoResult(ok: false, message: '包已安装，但清单加载失败：$_error');
    }
    final selected = await _select(result.id ?? '', installed: true);
    return PersonaIoResult(
      ok: selected.ok,
      pendingRestart: selected.pendingRestart,
      message: '${result.message}\n${selected.message}',
    );
  }

  Future<PersonaIoResult> exportActive({required String targetZip}) =>
      exportPack(active.id, targetZip: targetZip);

  Future<PersonaIoResult> exportPack(
    String id, {
    required String targetZip,
  }) async {
    final matches = _installed.where((p) => p.id == id);
    if (matches.isEmpty) {
      return const PersonaIoResult(ok: false, message: '没有这个人设包。');
    }
    final p = matches.first;
    if (p.builtIn) {
      return const PersonaIoResult(ok: false, message: '内置包随应用分发；导出只针对你自己装的包。');
    }
    final r = await _store.export(p.slug, targetZip: targetZip);
    return PersonaIoResult(ok: r.ok, message: r.message);
  }

  Future<PersonaIoResult> remove(String id) async {
    if (_selecting) return const PersonaIoResult(ok: false, message: '正在切换角色。');
    final matches = _packs.where((p) => p.id == id);
    if (matches.isEmpty) {
      return const PersonaIoResult(ok: false, message: '没有这个人设包。');
    }
    final target = matches.first;
    if (target.builtIn) {
      return const PersonaIoResult(ok: false, message: '内置包不能删除。');
    }
    if (_activeId == id) {
      final others = _packs.where((p) => p.id != id).toList();
      if (others.isEmpty) {
        return const PersonaIoResult(ok: false, message: '没有可替代的人设，不能删除当前包。');
      }
      final fallback = await _defaultId(others) ?? others.first.id;
      final saved = await switchTo(fallback);
      if (!saved.ok) {
        return PersonaIoResult(ok: false, message: '未删除：${saved.message}');
      }
    }
    _selecting = true;
    notifyListeners();
    try {
      await retireChat?.call(id);
      final r = await _store.remove(target.slug, builtIn: false);
      if (!r.ok) return PersonaIoResult(ok: false, message: r.message);
      if (!supportsHotSwitch) _markChanged(pack: true);
      await load();
      return PersonaIoResult(
        ok: true,
        pendingRestart: !supportsHotSwitch,
        message: supportsHotSwitch ? r.message : '${r.message}重启内核后生效。',
      );
    } on Object catch (error) {
      return PersonaIoResult(ok: false, message: '未删除：$error');
    } finally {
      _selecting = false;
      notifyListeners();
    }
  }

  Future<List<OndraPersona>> _readAll() async {
    final index =
        jsonDecode(await _bundle.loadString(indexPath)) as Map<String, dynamic>;
    final slugs = (index['packs'] as List).cast<String>();
    final builtIn = ((index['builtIn'] as List?) ?? const [])
        .cast<String>()
        .toSet();
    final out = <OndraPersona>[];
    final known = <String>{};
    for (final slug in slugs) {
      if (!isSafePersonaSlug(slug)) {
        throw const FormatException('资产清单 slug 不合法。');
      }
      final dir = 'assets/personas/$slug';
      final meta = jsonDecode(
        await _bundle.loadString('$dir/meta.json'),
      ) as Map<String, dynamic>;
      final skill = await _bundle.loadString('$dir/SKILL.md');
      final p = parsePersona(
        meta: meta,
        skillMarkdown: skill,
        assetDir: dir,
        builtIn: builtIn.contains(slug),
        storageSlug: slug,
      );
      if (!known.add(p.id)) throw FormatException('内置人设 ID 重复：${p.id}');
      out.add(p);
    }
    for (final slug in _store.installedSlugs()) {
      final p = _store.readInstalled(slug);
      if (p != null && known.add(p.id)) out.add(p);
    }
    return out;
  }

  static String? _idFor(List<OndraPersona> packs, String? wanted) {
    for (final p in packs) {
      if (p.id == wanted || p.slug == wanted) return p.id;
    }
    return null;
  }

  Future<String?> _defaultId(List<OndraPersona> packs) async {
    try {
      final index = jsonDecode(
        await _bundle.loadString(indexPath),
      ) as Map<String, dynamic>;
      return _idFor(packs, index['default'] as String?);
    } catch (_) {
      return null;
    }
  }
}

class PersonaSelectionResult {
  const PersonaSelectionResult({
    required this.ok,
    required this.message,
    this.pendingRestart = false,
  });
  final bool ok;
  final bool pendingRestart;
  final String message;
  String? get error => ok ? null : message;
}

class PersonaIoResult {
  const PersonaIoResult({
    required this.ok,
    required this.message,
    this.pendingRestart = false,
  });
  final bool ok;
  final String message;
  final bool pendingRestart;
}

final PersonaClient personaClient = PersonaClient();
String get ondraPersonaName => personaClient.displayName;
