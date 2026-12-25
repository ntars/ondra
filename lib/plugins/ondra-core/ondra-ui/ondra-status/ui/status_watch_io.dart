part of 'status_source_io.dart';

/// 先订阅再取基线。日志、备份等使用 inotify，只有内核无法推送时才监听库和 WAL。
Stream<StatusRevision> watchStatusRevisions({
  String? home,
  KernelStatus? events,
  bool memoryOnly = false,
}) {
  final root = '${home ?? ondraUserHome}/.ondra'.replaceAll(r'\', '/');
  final dsh = home == null ? Platform.environment['ONDRA_DSH_HOME'] : null;
  return _StatusWatch(
    root,
    dsh ?? '$root/dsh',
    events ?? kernelStatus,
    memoryOnly: memoryOnly,
  ).revisions;
}

class _StatusWatch {
  _StatusWatch(this.root, this.dsh, this.events, {required this.memoryOnly});

  final String root;
  final String dsh;
  final KernelStatus events;
  final bool memoryOnly;
  late final _database = {'$root/user/ondra.db', '$root/user/ondra.db-wal'};
  late final _files = <String>{
    if (!memoryOnly) ...[
      '$root/logs/ondra-code.log',
      '$root/logs/window.log',
      '$dsh/profiles/ondra/cordis.patch.yml',
    ],
  };
  late final _sessions = '$dsh/sessions';
  late final _snapshots = '$root/backups/snapshots';
  final _projects = <String>{};
  late final _directories = {
    Directory(root).parent.path,
    root,
    '$root/user',
    if (!memoryOnly) ...[
      '$root/logs',
      '$root/backups',
      _snapshots,
      dsh,
      '$dsh/profiles',
      '$dsh/profiles/ondra',
      _sessions,
    ],
  };

  final _listeners = <StreamSubscription<FileSystemEvent>>[];
  late final StreamController<bool> _changes = StreamController<bool>(
    onListen: () {
      events.addListener(_onCommit);
      _changes.add(true);
    },
    onCancel: () {
      _stopped = true;
      events.removeListener(_onCommit);
      _batch?.cancel();
      return _detach();
    },
  );
  Timer? _batch;
  bool _stopped = false;
  bool _treeChanged = true;
  int _sessionCount = 0;
  int _backupVersion = 0;
  bool _pushed = false;
  int? _databaseVersion;
  int _filesVersion = 0;

  // asyncMap 串行取版本，取数期间到达的下一批事件也不会漏掉。
  Stream<StatusRevision> get revisions =>
      _changes.stream.asyncMap(_read).distinct();

  void _onCommit() => _changes.add(false);

  void _onEvent(FileSystemEvent event) {
    if (_stopped || (event is FileSystemModifyEvent && !event.contentChanged)) {
      return;
    }
    for (final name in [
      event.path,
      if (event is FileSystemMoveEvent && event.destination != null)
        event.destination!,
    ]) {
      final path = name.replaceAll(r'\', '/');
      // 不监听读库也会触及的 -shm、临时文件或普通会话内容追加。
      if (!_database.contains(path) && !_files.contains(path)) {
        final manifest =
            path.startsWith('$_snapshots/') && path.endsWith('/manifest.json');
        final parent = File(path).parent.path;
        final entry =
            event is! FileSystemModifyEvent &&
            (_directories.contains(path) ||
                parent == _sessions ||
                parent == _snapshots ||
                _projects.contains(parent) ||
                (path.startsWith('$_sessions/') &&
                    path.endsWith('/session.v4.jsonl')));
        if (!manifest && !entry) continue;
        _treeChanged = true;
      }
      // 从第一条通知计时。持续写入也能更新，空闲时没有定时任务。
      _batch ??= Timer(const Duration(milliseconds: 180), () {
        _batch = null;
        _changes.add(true);
      });
    }
  }

  Future<void> _detach() async {
    final old = _listeners.toList();
    _listeners.clear();
    await Future.wait(old.map((s) => s.cancel()));
  }

  void _attach(String path) {
    if (_stopped || !FileSystemEntity.isWatchSupported) return;
    // 父目录也在监听。尚未建好的目录、还原时被替换的目录会随父级事件重挂。
    _listeners.add(
      Directory(path).watch().listen(
        _onEvent,
        onError: (Object error, StackTrace stack) {
          if (!_stopped && error is! FileSystemException) {
            _changes.addError(error, stack);
          }
        },
      ),
    );
  }

  Stream<String> _children(String path) async* {
    try {
      await for (final child in Directory(path).list(followLinks: false)) {
        if (_stopped) return;
        if (child is Directory) {
          _attach(child.path);
          yield child.path.replaceAll(r'\', '/');
        }
      }
    } on FileSystemException {
      // 首次使用时还没有会话或快照目录。
    }
  }

  Future<void> _bind() async {
    _treeChanged = false;
    await _detach();
    // 星图只依赖记忆。有推送时无需文件监听，降级时只关心数据库及其父目录。
    if (memoryOnly && _pushed) return;
    for (final path in _directories) {
      if (_pushed && path == '$root/user') continue;
      _attach(path);
    }
    if (memoryOnly) return;
    var sessions = 0;
    _projects.clear();
    await for (final project in _children(_sessions)) {
      _projects.add(project);
      await for (final session in _children(project)) {
        if (await File('$session/session.v4.jsonl').exists()) sessions++;
      }
    }
    final snapshots = <(String, DateTime, int)>[];
    await for (final snapshot in _children(_snapshots)) {
      final manifest = await FileStat.stat('$snapshot/manifest.json');
      snapshots.add((snapshot, manifest.modified, manifest.size));
    }
    // 清单可能在快照目录建好后才原子发布。
    _backupVersion = Object.hashAllUnordered(snapshots);
    _sessionCount = sessions;
  }

  Future<StatusRevision> _read(bool checkFiles) async {
    final push = events.available;
    final memory = events.memory;
    final emotion = memoryOnly ? 0 : events.emotion;
    if (_treeChanged || _pushed != push) {
      _pushed = push;
      await _bind();
      checkFiles = true;
    }
    if (checkFiles && !_stopped) {
      final stats = await Future.wait(
        [..._files, if (!push) ..._database].map(FileStat.stat),
      );
      final stamps = stats.map((f) => (f.modified, f.changed, f.size));
      _filesVersion = Object.hashAll(stamps.take(_files.length));
      _databaseVersion = push
          ? null
          : Object.hashAll(stamps.skip(_files.length));
    }
    return (
      database: _databaseVersion,
      memory: memory,
      emotion: emotion,
      files: _filesVersion,
      sessions: _sessionCount,
      backups: _backupVersion,
    );
  }
}
