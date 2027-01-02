import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../../../../app/bundled_runtime.dart';
import '../../../../../../app/data_maintenance.dart';
import '../../../../../../app/home_dir.dart';
import '../../../../../../app/independent_chat.dart';
import '../../../../../../app/kernel_status.dart';
import '../../../../../../app/model_api_connection_io.dart';
import '../../../../../../app/profile_patch_merge.dart';
import '../../../../../../app/runtime_seed.dart';
import 'scheduled_notifications_io.dart';
import '../../../../../../app/login_shell_environment.dart';
import '../../../ondra-developer/ui/inspection.dart';
import '../chat_client.dart';
import '../../../ondra-settings/ui/profile_config.dart';
import '../chat_history.dart';
import '../chat_history_io.dart';
import '../withdrawal_source_error.dart';
import 'desktop_role_io.dart';
import 'desktop_records_io.dart';
import 'desktop_roster_io.dart';
import 'desktop_model_pool_io.dart';
import 'desktop_session_io.dart';
import 'prompt_blocks_io.dart';
import 'rpc_frames.dart';

class _KernelLaunch {
  const _KernelLaunch({
    required this.exe,
    required this.leadingArgs,
    this.bundledRoot,
    this.securityPatch,
  });

  final String exe;
  final List<String> leadingArgs;
  final String? bundledRoot;
  final String? securityPatch;

  @override
  String toString() =>
      '${[exe, ...leadingArgs].join(' ')}'
      '${bundledRoot == null ? '' : '  [bundled $bundledRoot]'}';
}

class _Connection {
  _Connection(this.dailyLifeEndpoint);

  final File? dailyLifeEndpoint;
  Directory? roleLaunch;
  String? modelKey;
  final ready = Completer<void>();
  final closed = Completer<void>();
  final pending = <int, Completer<RpcFrame>>{};
  final frames = StreamController<RpcFrame>.broadcast();
  Process? process;
  StreamSubscription<String>? lines;
  StreamSubscription<String>? stderr;
  String? stderrLast;
  final stderrTail = <String>[];
  Object? failure;
  bool opening = true;
  bool proactiveQueued = false;
  int? proactiveTurn;
  bool identifiedTurns = false;
  bool bubbleReceipts = false;
  Timer? reminders;
  bool readingReminders = false;
  bool closing = false;
}

typedef _Reply = ({List<String> blocks, void Function()? confirm});

class _Turn {
  _Turn(this.inspection);
  final InspectedTurn? inspection;
  Future<RpcFrame>? receipt;
  bool waitingForPreviousTurn = false;
  String? sessionId;
  final output = StreamController<_Reply>();
  final events = StreamController<RpcFrame>();
  bool done = false;

  void finish([Object? error, StackTrace? stack]) {
    if (done) return;
    done = true;
    if (error != null) output.addError(error, stack);
    unawaited(output.close());
    unawaited(events.close());
  }
}

class StdioDshTransport
    implements
        DshTransport,
        SegmentedTransport,
        BatchTransport,
        ObservableTransport,
        ResumableDshTransport,
        WarmableDshTransport,
        ChatBubbleTiming,
        ProactiveTransport,
        DailyLifeTransport,
        KernelNumberedTransport {
  double _bubbleSpeed = 6;
  double _nightFactor = 1.6;
  String? _nightStart;
  String? _nightEnd;

  @override
  Duration get gapBeforeBubble {
    final now = DateTime.now();
    final clock =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final start = _nightStart;
    final end = _nightEnd;
    final night =
        start != null &&
        end != null &&
        start != end &&
        (start.compareTo(end) < 0
            ? clock.compareTo(start) >= 0 && clock.compareTo(end) < 0
            : clock.compareTo(start) >= 0 || clock.compareTo(end) < 0);
    return Duration(
      milliseconds: (300 * 6 / _bubbleSpeed * (night ? _nightFactor : 1))
          .round(),
    );
  }

  void _loadBubbleTiming() {
    String? read(String key, String camel) =>
        readPluginConfigField('ondra-rhythm', camel, dshHome: _dshHome) ??
        readPluginConfigField('ondra-rhythm', key, dshHome: _dshHome);
    double value(String key, String camel, double initial, int min, int max) {
      final n = double.tryParse(read(key, camel) ?? '');
      return n != null && n.isFinite ? n.clamp(min, max).toDouble() : initial;
    }

    _bubbleSpeed = value('chars-per-second', 'charsPerSecond', 6, 2, 20);
    _nightFactor = value('night-factor', 'nightFactor', 1.6, 1, 3);
    final night = read('night-enabled', 'nightEnabled') != 'false';
    _nightStart = night ? read('night-start', 'nightStart') ?? '23:00' : null;
    _nightEnd = night ? read('night-end', 'nightEnd') ?? '06:00' : null;
  }

  /// 接口保留字段：模型错误由 profile 里的插件上报，Dart 侧不再持有，恒为空。
  @override
  String? get modelConfigError => null;

  StdioDshTransport({
    this.binary,
    this.modelPool,
    this.boundPersonaId,
    this.onReady,
    this.onDisconnected,
    this.statusEvents,
    this.modelId = 'group/ntars',
    this.provider = 'magpie',
    Map<String, String>? environment,

    /// 是否继承登录 shell 环境（fixture 传 false：隔离环境不该被真实
    /// rc 文件污染，10s 探测也会拖死测试）。
    this.inheritLoginShellEnvironment = true,
    List<String> binaryArgs = const [],
    this.requestTimeout = const Duration(seconds: 30),
    this.startupTimeout,
    this.turnTimeout = const Duration(minutes: 10),
    this.closeTimeout = const Duration(seconds: 5),
    this.workingDirectory,
    this.previousClosed,
    String? resumeSessionId,
    bool desktopProactive = false,
  }) : desktopProactive = desktopProactive && supportsDesktopSessions,
       environment = Map.unmodifiable(environment ?? Platform.environment),
       binaryArgs = List.unmodifiable(binaryArgs),
       _sessionId = resumeSessionId;

  static bool get supportsDesktopSessions =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  final String? binary;
  final DesktopModelPool? modelPool;
  /// 安卓只有在角色、草稿和聊天记录都绑定成功后才能连接。
  final String? Function()? boundPersonaId;
  final KernelStatus? statusEvents;
  final void Function(StdioDshTransport, int)? onReady;
  final void Function(DshTransport, String)? onDisconnected;
  static int _connectionSerial = 0;
  final String modelId;
  final String provider;

  /// 提供时替代父进程环境，供子进程、profile 种子和日志共用。
  final Map<String, String> environment;

  /// 是否继承登录 shell 环境。
  final bool inheritLoginShellEnvironment;
  final List<String> binaryArgs;
  final Duration requestTimeout;

  /// 进程启动与 `initialize` 握手的独立超时。
  ///
  /// 普通请求的 [requestTimeout] 往往很短（测试用 180ms 验证“明确失败”），
  /// 但同一时限套在冷启动上会把 Node 启动慢一点误报成初始化超时。
  /// 不传时桌面沿用 [requestTimeout]；安卓首装要在低速存储上初始化插件和数据库，
  /// 给首次握手 90 秒，普通请求仍用原时限。
  final Duration? startupTimeout;

  /// 整轮硬上限，不是首 token 上限；本地长推理可由调用方进一步调高。
  final Duration turnTimeout;

  /// 正常关闭时等待内核 `shutdown` 应答及其落盘退出的时间上限。
  ///
  /// 超时后仍走强制终止，关闭流程不能无限挂着；该值独立于普通请求和
  /// 冷启动超时，测试可缩短以便验证超时兜底。
  final Duration closeTimeout;

  /// 内核的模型覆盖来自 profile 中的 magpie 插件；传输层只把 profile 路径
  /// 和环境交给子进程，不再解析 provider、密钥或写受管段。
  final String? workingDirectory;
  final Future<void>? previousClosed;

  /// 不扩充 DshTransport 接口，现有 mocks 无需实现；装配层换实例前必须 await。
  @override
  Future<void> close() async {
    final connection = _connection;
    if (connection == null) {
      await _retired;
      return;
    }
    if (connection.opening || connection.failure != null) {
      _disconnect(connection, StateError('连接已关闭'));
      await connection.closed.future;
      return;
    }
    _active?.finish(StateError('连接已关闭'));
    _active = null;
    // Keep the connection visible to `_call(connection, 'shutdown')`; the
    // response handler checks that it still belongs to the live transport.
    await _close(connection, graceful: true);
    if (identical(_connection, connection)) {
      statusEvents?.setAvailable(false);
      _connection = null;
      _retired = connection.closed.future;
    }
    await _retired;
  }

  _Connection? _connection;
  Future<void> _retired = Future.value();
  _Turn? _active;
  Future<void>? _warmupTask;

  // 本轮的原生内核编号，只读回界面层落盘关联；不写进消息正文，也不改发送行为。
  String? _promptKernelId;
  // 本条（`kernelId` 为 null 表示旧/混合内核没给编号）与它的**可显示**块数。
  // 缺编号的消息也入列：它的气泡要占掉对应数量的本地编号槽位，否则后面的
  // 编号会前移、认到邻条消息上。
  List<({String? kernelId, int blocks})> _assistantKernelMessages = const [];

  @override
  String? get promptKernelId => _promptKernelId;

  @override
  List<({String? kernelId, int blocks})> get assistantKernelMessages =>
      _assistantKernelMessages;
  final _usage = StreamController<StepUsage>.broadcast();
  DateTime? _stepStart;
  int _nextId = 1;
  static int _nextSession = 1;
  String? _sessionId;
  final bool desktopProactive;

  // 角色的会话指针与气泡记录必须一起切换。手机同样需要续聊，
  // 仅主动消息的环境变量、收件箱与事件订阅限于桌面。
  bool get _persistSession => desktopProactive || _personaId != null;
  late DesktopSession _desktop = DesktopSession(_dshHome);
  String? _personaId;
  String? get chatPersonaId => _personaId;
  JsonlChatHistoryStore? _personaHistory;
  DesktopRole? _role;
  DesktopRole? get role => _role;
  bool get replying =>
      _active != null ||
      _connection?.proactiveTurn != null ||
      _connection?.proactiveQueued == true;
  // 归档等操作走 RPC，生活表走独立的 HTTP 通道。两者都要在休眠、
  // 更新人设和停机维护前排空，但不应该在角色列表里显示为“正在回复”。
  int _dailyRequests = 0;
  bool get working =>
      replying ||
      _dailyRequests > 0 ||
      _warmupTask != null ||
      _connection?.opening == true ||
      _connection?.pending.isNotEmpty == true;
  Directory get roleDirectory => _desktop.pointer.parent;
  String get avatarDirectory => _role!.original ? '$_home/.ondra' : _role!.root;
  // 保存方法引用时固定这次绑定，手机复用连接后不能跟到下一个角色。
  Set<String> Function() get ownedSessions => _desktop.ownedSessions;

  bool _allowProactive = true;
  bool _chatBusy = false;
  void Function()? onUnexpectedClose;
  void Function()? onActivity;
  void allowProactive(bool enabled, {bool wake = false}) {
    _allowProactive = enabled;
    _refreshActivity(wake: wake);
  }

  @override
  void setChatBusy(bool busy) {
    if (!desktopProactive) return;
    _chatBusy = busy;
    try {
      _refreshActivity();
    } on FileSystemException catch (error) {
      // A temporary grant failure must not lose the user's submission.
      _log('desktop activity sync failed: ${error.message}');
    }
  }

  void _refreshActivity({bool wake = false}) {
    final connection = _connection;
    if (connection == null || connection.roleLaunch == null ||
        connection.opening || connection.closing) {
      return;
    }
    _signalActivity(connection, wake: wake);
  }

  void _signalActivity(_Connection connection, {bool wake = false}) {
    final launch = connection.roleLaunch;
    if (launch == null) return;
    final file = File('${launch.path}/activity');
    if (!_allowProactive || _chatBusy) {
      if (file.existsSync()) file.deleteSync();
      return;
    }
    writeDesktopRecord(file, wake ? 'wake' : 'active');
  }

  // Before the first upgrade, a fixed persona-core ID took precedence over
  // the loader's preference. Subsequent launches use the saved hot selection.
  String? previousDesktopPersona() {
    final dir = DesktopSession.directoryFor(_dshHome, '$_home/.ondra');
    return DesktopRoster.followsLoader(dir) ? null : _configuredPersona();
  }

  /// Multi-role transports are bound once, including all reconnects. A switch
  /// selects another client, it never repurposes an existing child process.
  ChatHistoryStore bindRole(String id, {required String initialId}) {
    if (!desktopProactive || _connection != null || _personaId != null) {
      throw StateError('角色只能在新建的桌面连接上绑定。');
    }
    final home = '$_home/.ondra';
    final root = readPluginConfigField(
      'ondra-path-layout',
      'root',
      dshHome: _dshHome,
    )?.trim();
    final path = root != null && root.isNotEmpty
        ? root
        : environment['ONDRA_HOME'] ?? home;
    final original = _configuredPersona() ?? initialId;
    final desktop = DesktopSession.forPersona(
      home: _dshHome,
      workspace: _workspace,
      personaId: id,
      dataRoot: home,
      legacyOwner: original,
    );
    _role = DesktopRole.bind(
      personaId: id,
      initialId: original,
      dataRoot: path.startsWith('~/') || path.startsWith('~\\')
          ? '$_home/${path.substring(2)}'
          : path,
      dshHome: _dshHome,
      sessions: desktop.pointer.parent.parent,
    );
    _desktop = desktop;
    // The roster grants permission after the role binding is verified.
    _allowProactive = false;
    _personaId = id;
    return _personaHistory = JsonlChatHistoryStore(path: desktop.historyPath);
  }

  /// 和内核一样优先使用手动固定的人设，其余跟随加载器。
  String? _configuredPersona() {
    for (final (plugin, key) in const [
      ('ondra-persona-core', 'persona-id'),
      ('ondra-persona-core', 'personaId'),
      ('ondra-persona-loader', 'active-persona'),
      ('ondra-persona-loader', 'activePersona'),
    ]) {
      final id = readPluginConfigField(
        plugin,
        key,
        dshHome: _dshHome,
      )?.trim().toLowerCase();
      if (id != null && RegExp(r'^[a-z][a-z0-9_-]{1,63}$').hasMatch(id)) {
        return id;
      }
    }
    return null;
  }

  /// 仅在内核停机时绑定。单改关系身份不影响会话，重新连接复用原历史。
  ChatHistoryStore? preparePersona(String fallbackId, {bool reload = false}) {
    if (_connection != null || _role != null) throw StateError('请在内核停止后切换人设。');
    final id = _configuredPersona() ?? fallbackId;
    if (id == _personaId && !reload && _desktop.pointer.parent.existsSync()) {
      return _personaHistory;
    }
    final desktop = DesktopSession.forPersona(
      home: _dshHome,
      workspace: _workspace,
      personaId: id,
      dataRoot: '$_home/.ondra',
    );
    _desktop = desktop;
    _personaId = id;
    _sessionId = null;
    _newSessionSelected = false;
    _stepStart = null;
    return _personaHistory = JsonlChatHistoryStore(path: desktop.historyPath);
  }

  final _proactive = StreamController<ChatHistoryRecord>.broadcast();
  Future<void> _rebinding = Future.value();
  bool _newSessionSelected = false;
  @override
  Stream<ChatHistoryRecord> get proactiveMessages => _proactive.stream;
  String _newId() =>
      'ondra-${DateTime.now().microsecondsSinceEpoch}-${_nextSession++}';
  String? _lastError;
  @override
  Stream<StepUsage> get usage => _usage.stream;
  String? get lastError => _lastError;

  @override
  String? get sessionId => _sessionId;

  @override
  Future<Map<String, dynamic>> dailyLife(Map<String, Object?> request) async {
    _dailyRequests++;
    try {
      return await _dailyLife(request);
    } finally {
      _dailyRequests--;
    }
  }

  Future<Map<String, dynamic>> _dailyLife(Map<String, Object?> request) async {
    await connect();
    final connection = _connection;
    final file = connection?.dailyLifeEndpoint;
    if (connection == null || file == null) {
      throw StateError('当前连接不支持每日生活');
    }
    final info = await file.exists()
        ? jsonDecode(await file.readAsString())
        : null;
    if (info is! Map ||
        info['pid'] != connection.process?.pid ||
        info['port'] is! int ||
        info['token'] is! String) {
      throw StateError('当前内核没有加载每日生活');
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..findProxy = (_) => 'DIRECT';
    try {
      final call = await client.post('127.0.0.1', info['port'] as int, '/');
      call.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${info['token']}',
      );
      call.headers.contentType = ContentType.json;
      call.write(jsonEncode(request));
      final response = await call.close().timeout(const Duration(seconds: 90));
      final body = await utf8.decoder
          .bind(response)
          .timeout(const Duration(seconds: 5))
          .join();
      final data = jsonDecode(body) as Map;
      _checkConnection(connection);
      if (response.statusCode != HttpStatus.ok) {
        throw StateError(data['error']?.toString() ?? '每日生活请求失败');
      }
      return Map<String, dynamic>.from(data['value'] as Map);
    } finally {
      client.close(force: true);
    }
  }

  String get _home {
    // Android 的环境变量可能指向 / 或缓存目录，必须与 profile 种子目录一致。
    if (Platform.isAndroid) return ondraUserHome;
    for (final key in ['HOME', 'USERPROFILE']) {
      final value = environment[key];
      if (value != null && value.isNotEmpty) return value;
    }
    return Directory.current.path;
  }

  String get _dshHome => environment['ONDRA_DSH_HOME'] ?? '$_home/.ondra/dsh';

  static bool _isWarningNoise(String line) {
    if (line.startsWith('(node:') && line.contains('Warning:')) return true;
    if (line.startsWith('(Use `node --trace-')) return true;
    if (line.startsWith('ExperimentalWarning:')) return true;
    if (line.startsWith('DeprecationWarning:')) return true;
    return false;
  }

  /// Dart 侧不再持有密钥，保留这个接缝让日志/错误路径不因删除写入器而断。
  /// 插件侧若要上报敏感字段，在这里统一脱敏即可。
  String _redact(String value) => value;

  void _log(String message) {
    try {
      final dir = Directory('$_home/.ondra/logs');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      File('${dir.path}/transport.log').writeAsStringSync(
        '${DateTime.now().toIso8601String()}  $message\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // 日志失败不能影响连接。
    }
  }

  @override
  Future<void> connect() {
    final current = _connection;
    if (current != null) return current.ready.future;
    final connection = _Connection(
      Platform.isAndroid
          ? null
          : File(
              '$_dshHome/daily-life.$pid.${DateTime.now().microsecondsSinceEpoch}.endpoint',
            ),
    );
    _connection = connection;
    unawaited(_open(connection, _retired));
    return connection.ready.future;
  }

  @override
  Future<void> warmupModel() {
    final running = _warmupTask;
    if (running != null) return running;
    final task = _runWarmup();
    _warmupTask = task;
    return task.whenComplete(() {
      if (identical(_warmupTask, task)) _warmupTask = null;
    });
  }

  Future<void> _runWarmup() async {
    await connect();
    final connection = _connection;
    if (connection == null) throw StateError('内核未连接');
    await _call(
      connection,
      'ondra/model/warmup',
      const {},
      timeout: turnTimeout,
      disconnectOnTimeout: false,
    );
  }

  /// 原角色保留原工作区，后来加入的角色分别使用自己的工作区。
  String get _workspace {
    if (_role case final role? when !role.original) {
      return '${role.root}/workspace';
    }
    final configured = environment['ONDRA_WORKSPACE_ROOT'];
    if (configured != null && configured.trim().isNotEmpty) {
      return configured;
    }
    final explicit = workingDirectory;
    if (explicit != null && explicit.trim().isNotEmpty) {
      return explicit;
    }
    return '$_home/.ondra/workspace';
  }

  void _checkConnection(_Connection connection) {
    if (connection.failure != null) throw connection.failure!;
    if (!identical(_connection, connection)) throw StateError('内核连接已失效');
  }

  Future<void> _open(_Connection connection, Future<void> retired) async {
    try {
      // 上一个进程彻底退出后才可打开同一份会话库。
      await retired;
      await previousClosed;
      _checkConnection(connection);
      if (boundPersonaId != null &&
          (_personaId == null || boundPersonaId!() != _personaId)) {
        throw StateError('未能确认聊天记录所属角色，请在设置中重新选择角色并重连。');
      }
      final seed = await prepareRuntimeProfile(dshHome: _dshHome);
      _checkConnection(connection);
      // 自动断线重连不能拿上个角色的会话号启动已改过人设的内核。
      final role = _role;
      if (role == null &&
          _personaId != null &&
          (_configuredPersona() ?? _personaId) != _personaId) {
        throw StateError('人设已改变，请在设置中重连内核。');
      }
      _loadBubbleTiming();
      if (seed.outcome != RuntimeSeedOutcome.alreadyPresent) {
        _log('profile seed: $seed');
      }
      // 登录 shell 环境继承（照抄官方 login-shell-environment 协议）：
      // Dock/Finder 启动只继承会话管理器环境，用户在 rc 文件里的
      // PATH/代理/模型变量内核子进程看不到。探测失败（超时/无 shell）
      // 不拦启动，退回继承环境。
      var childEnvironment = environment;
      if ((Platform.isMacOS || Platform.isLinux) &&
          inheritLoginShellEnvironment &&
          !IndependentChat.active) {
        try {
          final shellEnv = await LoginShellEnvironment.read().timeout(
            const Duration(seconds: 12),
          );
          if (shellEnv != null && shellEnv.isNotEmpty) {
            childEnvironment = LoginShellEnvironment.merge(
              environment,
              shellEnv,
            );
            _log('login shell environment: +${shellEnv.length} vars');
          }
        } catch (_) {
          // 探测挂了不该拦内核。
        }
      }
      // P1 起模型覆盖由 profile 内的 magpie 插件提供；内核用 --profile 与 DSH_HOME
      // 读取同一份 profile。传输层不再解析 provider/密钥，也不写受管段。
      final launch = await _resolveLaunch();
      final userSource = ModelApiConnection.patchFile(_dshHome);
      final profile = '$_dshHome/profiles/$ondraRuntimeProfileName';
      final automatic = File('$profile/desktop-model.patch.yml');
      String? route;
      if (userSource.existsSync()) {
        route = userSource.path;
      } else if (automatic.existsSync()) {
        final seed = File('$profile/cordis.patch.yml');
        if (!seed.existsSync() ||
            !hasCustomDesktopModelRoute(seed.readAsStringSync())) {
          route = automatic.path;
        }
      } else if (launch.bundledRoot != null) {
        throw StateError('缺少桌面模型路由，请重新安装空谷后重试。');
      }
      _checkConnection(connection);
      _log('launch: $launch');
      final workspace = _workspace;
      try {
        Directory(workspace).createSync(recursive: true);
      } on FileSystemException catch (error) {
        throw StateError('无法创建工作区 $workspace：${error.message}');
      }
      final path = [
        File(launch.exe).parent.path,
        childEnvironment['PATH'] ??
            (Platform.isWindows ? '' : '/usr/bin:/bin:/usr/sbin:/sbin'),
      ].join(Platform.isWindows ? ';' : ':');
      File? rolePatch, acknowledgement;
      if (desktopProactive) {
        connection.roleLaunch = Directory(_dshHome).createTempSync('.desktop-');
      }
      if (role != null) {
        final directory = connection.roleLaunch!;
        rolePatch = File('${directory.path}/role.patch.yml')
          ..writeAsStringSync(role.overlay);
        acknowledgement = File('${directory.path}/bound.json');
      }
      final admission = role == null ? null : modelPool?.register(role.id);
      connection.modelKey = admission?['ONDRA_MODEL_POOL_KEY'];
      final process = await Process.start(
        launch.exe,
        [
          ...launch.leadingArgs,
          ...binaryArgs,
          '--profile',
          ondraRuntimeProfileName,
          if (launch.securityPatch != null &&
              File(launch.securityPatch!).existsSync()) ...[
            '--patch',
            launch.securityPatch!,
          ],
          if (route != null) ...['--patch', route],
          if (rolePatch != null) ...['--patch', rolePatch.absolute.path],
        ],
        environment: {
          ...childEnvironment,
          ...?admission,
          if (role != null) ...role.environment(acknowledgement!),
          'DSH_HOME': _dshHome,
          if (connection.dailyLifeEndpoint case final file?)
            'ONDRA_DAILY_LIFE_ENDPOINT_FILE': file.absolute.path,
          if (desktopProactive) ...{
            'ONDRA_DESKTOP_SESSION_FILE': _desktop.pointer.absolute.path,
            'ONDRA_DESKTOP_ACTIVITY': '${connection.roleLaunch!.absolute.path}/activity',
          },
          'ONDRA_ACTIVE_PROFILE': '$_dshHome/profiles/$ondraRuntimeProfileName',
          if (launch.bundledRoot != null)
            'ONDRA_RUNTIME_ROOT': Directory(launch.bundledRoot!).parent.path,
          if ((childEnvironment['MAGPIE_API_KEY'] ?? '').isEmpty)
            'MAGPIE_API_KEY': 'ondra-local',
          'ONDRA_DESKTOP_IN_PROCESS': '1',
          'ONDRA_WORKSPACE_ROOT': workspace,
          'PATH': path,
          // 同目录依赖由 RUNPATH=$ORIGIN 解析，不污染其他架构的子进程。
          if (Platform.isAndroid) 'HOME': _home,
        },
        workingDirectory: workspace,
        includeParentEnvironment: false,
      );
      connection.process = process;
      _checkConnection(connection);
      connection.lines = process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) {
              if (connection.failure != null) return;
              final frame = RpcFrame.decode(line);
              if (frame == null) return;
              if (frame.isResponse && frame.id != null) {
                connection.pending.remove(frame.id)?.complete(frame);
              } else if (frame.isRequest && frame.method == 'ondra/bubble') {
                connection.frames.add(frame);
              } else if (frame.isNotification) {
                if (frame.method == 'ondra.status.changed' ||
                    frame.method == 'ondra.status.unavailable') {
                  if (identical(_connection, connection) &&
                      !connection.closing) {
                    if (frame.method == 'ondra.status.changed') {
                      statusEvents?.receive(frame.params?['changed']);
                    } else {
                      statusEvents?.setAvailable(false);
                    }
                  }
                  return;
                }
                if (connection.ready.isCompleted) _ingestUsage(frame);
                if (!desktopProactive ||
                    !_consumeProactive(connection, frame)) {
                  connection.frames.add(frame);
                }
              }
            },
            onError: (Object error, StackTrace stack) {
              _disconnect(connection, error, stack: stack);
            },
          );
      connection.stderr = process.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) {
              final text = line.trim();
              if (text.isNotEmpty && !_isWarningNoise(text)) {
                connection.stderrLast = _redact(text);
                // 只保留最后一行会把真正的错误淹没：Node 崩溃前常先打印
                // 版本横幅（如 `Node.js v26.13.1`），UI 只剩下这一句，
                // 用户和排障日志都看不到根因。保留一个短尾窗。
                connection.stderrTail.add(_redact(text));
                if (connection.stderrTail.length > 8) {
                  connection.stderrTail.removeAt(0);
                }
                _log('stderr: ${_redact(text)}');
              }
            },
            onError: (Object error, StackTrace stack) {
              _disconnect(connection, error, stack: stack);
            },
          );
      unawaited(
        process.stdin.done.then<void>(
          (_) {},
          onError: (Object error, StackTrace stack) {
            _disconnect(connection, error, stack: stack);
          },
        ),
      );
      unawaited(
        process.exitCode.then((code) {
          // 优先展示最后一行看起来像异常/错误的信息；否则退到整个尾部。
          final detail =
              _errorDetail(connection.stderrTail) ?? connection.stderrLast;
          _disconnect(
            connection,
            StateError(
              '内核进程已退出（exit $code）'
              '${detail == null ? '' : '：$detail'}',
            ),
          );
        }),
      );
      _log('process started, pid=${process.pid}; sending initialize');
      final handshake = await _call(
        connection,
        'initialize',
        {
          'cwd': workspace,
          'provider': provider,
          'model': modelId,
          if (statusEvents != null || boundPersonaId != null)
            'capabilities': {
              if (statusEvents != null) 'ondraStatusEvents': true,
              if (boundPersonaId != null) 'ondraPersona': true,
            },
          // 推理能力/默认档位由受管 profile 提供。SDK 的 adapterDefaults 投影
          // 会在 resume 时重新解析，不能给非推理模型硬传 reasoningEffort: off。
        },
        timeout:
            startupTimeout ??
            (Platform.isAndroid ? const Duration(seconds: 90) : null),
      );
      final capabilities = handshake.result?['capabilities'];
      connection.identifiedTurns =
          capabilities is Map && capabilities['identifiedTurns'] == true;
      connection.bubbleReceipts =
          capabilities is Map && capabilities['ondraBubbles'] == true;
      _checkConnection(connection);
      // 必须在 session/resume 和模型预热之前验证实际加载结果。
      if (boundPersonaId != null &&
          (capabilities is! Map ||
              capabilities['ondraPersonaId'] != _personaId ||
              boundPersonaId!() != _personaId)) {
        throw StateError('内核未加载当前角色，请检查人设包并在设置中重新选择角色。');
      }
      if (statusEvents case final events?) {
        events.setAvailable(
          capabilities is Map && capabilities['ondraStatusEvents'] == true,
        );
        _log(
          events.available
              ? 'status events enabled'
              : 'status events unavailable',
        );
      }
      final sessionId = _sessionId;
      if (role != null) role.verify(acknowledgement!, process.pid);
      if (_persistSession) {
        _rebinding = _bindSession(connection);
        await _rebinding;
        _checkConnection(connection);
        _signalActivity(connection);
      } else if (sessionId != null) {
        await _call(connection, 'session/resume', {'sessionId': sessionId});
        _checkConnection(connection);
      }
      _lastError = null;
      _turnSettled = null;
      connection.ready.complete();
      _log('initialize ok');
      onReady?.call(this, ++_connectionSerial);
      if ((Platform.isMacOS || Platform.isWindows) &&
          capabilities is Map &&
          capabilities['scheduledReceipts'] == true) {
        final reminders = ScheduledNotifications(
          Directory('$_dshHome/desktop-receipts'),
        );
        unawaited(_readReminders(connection, reminders));
        connection.reminders = Timer.periodic(
          const Duration(seconds: 10),
          (_) => unawaited(_readReminders(connection, reminders)),
        );
      }
    } catch (error, stack) {
      _disconnect(connection, error, stack: stack);
    } finally {
      connection.opening = false;
      if (connection.failure != null) await _close(connection);
    }
  }

  Future<void> _bindSession(_Connection connection) async {
    final previous = _sessionId ?? _desktop.saved(_workspace);
    final id = _sessionId = previous ?? _newId();
    _desktop.select(id);
    if (previous != null && !_newSessionSelected) {
      try {
        await _call(connection, 'session/resume', {'sessionId': id});
      } on StateError catch (e) {
        // A crash can leave a newly selected id before DSH persisted its first event.
        if (!RegExp(
          r'not found|does not exist|no persisted session',
          caseSensitive: false,
        ).hasMatch(e.toString())) {
          rethrow;
        }
        await _call(connection, 'session/working-directory/get', {
          'sessionId': id,
        });
      }
    } else {
      await _call(connection, 'session/working-directory/get', {
        'sessionId': id,
      });
    }
    if (_sessionId != id) return;
    _newSessionSelected = false;
    if (!desktopProactive) return;
    try {
      final role = _role;
      final ledger = role == null ? null : '${role.root}/user/proactive-state.json';
      for (final record in _desktop.replay(id, ledger: ledger)) {
        _proactive.add(record);
      }
    } on Object catch (error) {
      _log('主动收件记录读取失败：$error');
    }
  }

  bool _consumeProactive(_Connection connection, RpcFrame frame) {
    final payload = frame.params;
    if (frame.method != 'session.event' ||
        payload == null ||
        payload['sessionId'] != _sessionId) {
      return false;
    }
    final event = payload['event'];
    if (event is! Map || event['data'] is! Map) return false;
    final data = event['data'] as Map;
    final type = event['type'];
    if (type == 'plugin:ondra/proactive') {
      final record = DesktopSession.delivery(data, data['segments']);
      if (record != null) _proactive.add(record);
      return true;
    }
    if (type == 'agent/inbox/spliced' && data['inserted'] is List) {
      for (final message in data['inserted'] as List) {
        if (message is Map &&
            message['source'] is Map &&
            message['source']['kind'] == 'ondra-proactive') {
          connection.proactiveQueued = true;
        }
      }
    }
    if (type == 'turn/start' && connection.proactiveQueued) {
      connection.proactiveTurn = data['turn'] as int?;
      connection.proactiveQueued = false;
      onActivity?.call();
    }
    if (connection.proactiveTurn == null) return false;
    if (type == 'turn/end' && data['turn'] == connection.proactiveTurn) {
      connection.proactiveTurn = null;
      onActivity?.call();
    }
    return true;
  }

  void _ingestUsage(RpcFrame frame) {
    if (frame.method != 'session.event') return;
    final payload = frame.params;
    if (payload == null ||
        _sessionId == null ||
        payload['sessionId'] != _sessionId) {
      return;
    }
    if (sessionEventType(payload) == 'step/start') {
      _stepStart = sessionEventTime(payload);
      return;
    }
    final tokens = usageOfSessionEvent(payload);
    if (tokens == null) return;
    final at = sessionEventTime(payload);
    final elapsed = (_stepStart != null && at != null)
        ? at.difference(_stepStart!)
        : Duration.zero;
    _stepStart = null;
    _usage.add(StepUsage(tokens: tokens, elapsed: elapsed));
  }

  @override
  void resetSession() {
    if (_active != null) stop();
    _sessionId = _persistSession ? _newId() : null;
    _stepStart = null;
    if (_persistSession) {
      _newSessionSelected = true;
      _desktop.select(_sessionId!);
      final connection = _connection;
      if (connection != null &&
          connection.ready.isCompleted &&
          !connection.closing &&
          connection.failure == null) {
        connection.proactiveQueued = false;
        connection.proactiveTurn = null;
        _rebinding = _bindSession(connection);
        unawaited(
          _rebinding.catchError((Object error) => _log('新会话绑定失败：$error')),
        );
      }
    }
  }

  @override
  Stream<String> send(
    String text, {
    List<ChatAttachment> attachments = const [],
  }) => _sendReplies([SendDraft(text: text, attachments: attachments)])
      .map((reply) => reply.blocks.join());

  @override
  Stream<ChatChunk> sendChunked(
    String text, {
    List<ChatAttachment> attachments = const [],
  }) => sendBatch([SendDraft(text: text, attachments: attachments)]);

  @override
  Stream<ChatChunk> sendObserved(
    String text,
    List<ChatAttachment> attachments,
    InspectedTurn inspection,
  ) => sendBatch([SendDraft(text: text, attachments: attachments)], inspection: inspection);

  @override
  Stream<ChatChunk> sendBatch(
    List<SendDraft> messages, {
    InspectedTurn? inspection,
    bool confirmBubbles = false,
  }) {
    final chunks = ChatChunkSequence();
    return _sendReplies(
      messages,
      inspection: inspection,
      confirmBubbles: confirmBubbles,
    ).expand((reply) => chunks.split(reply.blocks, onDisplayed: reply.confirm));
  }

  Stream<_Reply> _sendReplies(
    List<SendDraft> messages, {
    InspectedTurn? inspection,
    bool confirmBubbles = false,
  }) {
    final turn = _Turn(inspection);
    turn.output.onListen = () {
      if (_active != null) {
        turn.finish(StateError('已有一轮对话正在生成'));
        return;
      }
      _active = turn;
      final settled = _turnSettled;
      if (settled == null) {
        unawaited(_send(turn, messages, confirmBubbles));
      } else {
        inspection?.mark('等待上一轮结束');
        turn.waitingForPreviousTurn = true;
        unawaited(
          settled.then<void>(
            (_) {
              turn.waitingForPreviousTurn = false;
              if (identical(_turnSettled, settled)) _turnSettled = null;
              if (!turn.done) unawaited(_send(turn, messages, confirmBubbles));
            },
            onError: (Object error, StackTrace stack) {
              if (identical(_active, turn)) _active = null;
              turn.finish(error, stack);
            },
          ),
        );
      }
    };
    turn.output.onCancel = () {
      if (!turn.done && identical(_active, turn)) stop();
    };
    return turn.output.stream;
  }

  Future<void> _send(
    _Turn turn,
    List<SendDraft> messages,
    bool confirmBubbles,
  ) async {
    StreamSubscription<RpcFrame>? sub;
    Timer? timer;
    try {
      // 只报告本轮自己的编号：先清掉上一轮的，避免迟到读取拿到旧号。
      _promptKernelId = null;
      _assistantKernelMessages = <({String? kernelId, int blocks})>[];
      final blocks = await promptBlocks(messages, local: true, stopped: () => turn.done);
      if (turn.done) return;
      await connect();
      if (turn.done) return;
      final connection = _connection!;
      _checkConnection(connection);
      await _rebinding;
      final sessionId = _sessionId ??= _newId();
      _stepStart = null;
      turn.sessionId = sessionId;
      final inspection = turn.inspection;
      final receipts = confirmBubbles && connection.bubbleReceipts;
      inspection?.sessionId = sessionId;
      inspection?.mark('会话已就绪');
      sub = connection.frames.stream.listen((frame) {
        if (turn.done) return;
        if (frame.method != 'session.event' &&
            !(receipts && frame.isRequest && frame.method == 'ondra/bubble') &&
            !(frame.method == 'ondra.inspection' && inspection?.active == true)) {
          return;
        }
        final payload = frame.params;
        if (payload == null || payload['sessionId'] != sessionId) return;
        turn.events.add(frame);
      });
      timer = Timer(turnTimeout, () {
        if (!turn.done) {
          _disconnect(
            connection,
            TimeoutException('内核轮次超时（未收到 turn/end）', turnTimeout),
          );
        }
      });
      final receipt = await (turn.receipt = _call(
        connection,
        'session/prompt',
        {
          'sessionId': sessionId,
          'contentBlocks': blocks,
          if (receipts) 'ondraBubbles': true,
          'ondraInspect': ?inspection?.requestMode,
        },
      ));
      if (turn.done) return;
      final messageId = receipt.result?['messageId'];
      if (messageId is String && messageId.isNotEmpty) {
        _promptKernelId = messageId;
      }
      inspection?.mark('内核已接收');
      var belongsToPrompt = !connection.identifiedTurns;
      var deliveredBlocks = 0;
      await for (final frame in turn.events.stream) {
        if (turn.done) return;
        final payload = frame.params!;
        if (frame.method == 'ondra/bubble') {
          if (!belongsToPrompt || messageId == null || payload['messageId'] != messageId) {
            continue;
          }
          final text = payload['text'];
          if (text is! String || text.trim().isEmpty) {
            throw StateError('分条回复正文为空');
          }
          turn.output.add((
            blocks: [text],
            confirm: () {
              if (turn.done || connection.closing || !identical(_connection, connection)) return;
              try {
                connection.process!.stdin.writeln(jsonEncode({
                  'jsonrpc': '2.0',
                  'id': frame.id,
                  'result': {'displayed': true},
                }));
              } catch (error, stack) {
                _disconnect(connection, error, stack: stack);
              }
            },
          ));
          deliveredBlocks++;
          continue;
        }
        if (frame.method == 'ondra.inspection') {
          if (messageId != null && payload['messageId'] == messageId) {
            inspection?.report(payload['report']);
          }
          continue;
        }
        final event = payload['event'];
        if (event is Map && event['data'] is Map) {
          final id = event['data']['messageId'];
          if (event['type'] == 'turn/start' && id != null) {
            belongsToPrompt = id == messageId;
            if (belongsToPrompt && inspection != null) {
              final number = event['data']['turn'];
              if (number is int) inspection.kernelTurn = number;
              inspection.mark('内核开始处理');
            }
          }
          if (isTurnEnd(payload) && id != null && id != messageId) continue;
        }
        if (!belongsToPrompt) continue;
        final error = errorOfSessionEvent(payload);
        if (error != null && WithdrawalSourceUnavailable.matches(error)) {
          throw const WithdrawalSourceUnavailable();
        }
        if (error != null) throw StateError(error);
        final blocks = replyBlocksOfSessionEvent(payload);
        if (blocks.isNotEmpty) {
          // 记下这条助手消息自己的内核编号（`data.message.id`，可能为 null）
          // 与它的可显示块数。没有编号的消息也要记：它的气泡要占掉相应数量
          // 的本地编号槽位，避免后面的编号前移认到邻条上。
          final kernelId = assistantMessageIdOfSessionEvent(payload);
          _assistantKernelMessages.add((kernelId: kernelId, blocks: blocks.length));
          // assistant/message closes the same SDK stream. Do not display it twice.
          if (deliveredBlocks < blocks.length) {
            turn.output.add((blocks: blocks.sublist(deliveredBlocks), confirm: null));
          }
          deliveredBlocks = 0;
        }
        if (isTurnEnd(payload)) break;
      }
      if (turn.done) return;
      _lastError = null;
      if (identical(_active, turn)) _active = null;
      turn.finish();
    } catch (error, stack) {
      if (!turn.done) {
        _lastError = '$error';
        if (identical(_active, turn)) _active = null;
        turn.finish(error, stack);
      }
    } finally {
      timer?.cancel();
      await sub?.cancel();
      if (identical(_active, turn)) _active = null;
    }
  }

  Future<_KernelLaunch> _resolveLaunch() async {
    if (binary != null && binary!.isNotEmpty) {
      return _KernelLaunch(exe: binary!, leadingArgs: const []);
    }
    final fromEnv = environment['ONDRA_DSH_BIN'];
    if (fromEnv != null && fromEnv.isNotEmpty) {
      return _KernelLaunch(exe: fromEnv, leadingArgs: const []);
    }
    final bundled = ondraBundledRuntime;
    if (bundled != null) {
      return _KernelLaunch(
        exe: bundled.nodePath,
        leadingArgs: [bundled.dshEntry],
        bundledRoot: bundled.rootDir,
        securityPatch: bundled.securityPatchPath,
      );
    }
    if (Platform.isAndroid) {
      throw StateError('未能加载安卓内核，请检查安装包架构与可用空间。');
    }
    return _KernelLaunch(exe: _systemDsh(), leadingArgs: const []);
  }

  String _systemDsh() {
    final home = _home;
    final candidates = <String>[
      '/opt/homebrew/bin/dsh',
      '/usr/local/bin/dsh',
      '/usr/bin/dsh',
      '$home/.npm-global/bin/dsh',
      '$home/.local/bin/dsh',
      '$home/.volta/bin/dsh',
      '$home/.bun/bin/dsh',
      '$home/.local/share/pnpm/dsh',
    ];
    void expandVersions(String pattern) {
      try {
        for (final dir in Directory(pattern).listSync()) {
          final candidate = '${dir.path}/bin/dsh';
          if (File(candidate).existsSync()) candidates.add(candidate);
        }
      } on FileSystemException {
        // 未安装对应版本管理器时跳过。
      }
    }

    expandVersions('$home/.nvm/versions/node');
    expandVersions('$home/.workbuddy/binaries/node/versions');
    expandVersions('$home/.asdf/installs/nodejs');
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }
    return 'dsh';
  }

  @override
  void dispose() {
    final connection = _connection;
    if (connection != null) {
      _disconnect(connection, StateError('传输层已释放'), disposing: true);
    }
  }

  @override
  void stop() {
    final turn = _active;
    final connection = _connection;
    // A handshake has no live conversations or admitted prompts.
    if (connection?.opening == true) {
      _disconnect(connection!, StateError('生成已停止'));
      return;
    }
    if (turn == null) return;
    _active = null;
    turn.finish(StateError('生成已停止'));
    final receipt = turn.receipt;
    if (connection == null || receipt == null) return;
    _turnSettled = _cancelTurn(connection, turn.sessionId!, receipt);
    _turnSettled!.ignore();
  }

  Future<void>? _turnSettled;

  @override
  bool get isConnected =>
      _connection?.ready.isCompleted == true && _connection?.failure == null;

  Future<void> _cancelTurn(
    _Connection connection,
    String sessionId,
    Future<RpcFrame> receipt,
  ) async {
    try {
      final id = (await receipt).result?['messageId'];
      if (id is! String || id.isEmpty) throw StateError('内核未返回本轮消息编号');
      await _call(connection, 'session/cancel', {
        'sessionId': sessionId,
        'messageId': id,
      }, disconnectOnTimeout: false);
    } catch (error) {
      _lastError = '未确认本轮停止：$error';
      _log(_lastError!);
      // A legacy kernel can still finish its own turn. Wait before allowing
      // another subscription to consume events from that same session.
      if (identical(_connection, connection)) {
        await _call(
          connection,
          'session/wait',
          {'sessionId': sessionId},
          timeout: turnTimeout,
          disconnectOnTimeout: false,
        );
      }
    }
  }

  Future<void> _readReminders(
    _Connection connection,
    ScheduledNotifications reminders,
  ) async {
    if (connection.closing ||
        connection.failure != null ||
        connection.readingReminders) {
      return;
    }
    connection.readingReminders = true;
    try {
      final response = await _call(connection, 'ondra/reminders/receipts', {
        'seen': reminders.seen,
      }, disconnectOnTimeout: false);
      final receipts = response.result?['receipts'];
      if (receipts is List &&
          !connection.closing &&
          identical(_connection, connection)) {
        await reminders.consume(receipts);
      }
    } catch (error) {
      if (!connection.closing) _log('提醒送达状态读取失败：$error');
    } finally {
      connection.readingReminders = false;
    }
  }

  void _disconnect(
    _Connection connection,
    Object error, {
    StackTrace? stack,
    bool disposing = false,
  }) {
    if (connection.failure != null) return;
    if (_redact('$error') != '$error') error = StateError(_redact('$error'));
    // 初始化与主动关停由调用者处理。旧进程退出不能把新连接标成离线。
    final current = identical(_connection, connection);
    final unexpected =
        current && !connection.opening && !connection.closing && !disposing;
    connection.failure = error;
    if (current) {
      statusEvents?.setAvailable(false);
      _connection = null;
      _retired = connection.closed.future;
      _lastError = '$error';
      _stepStart = null;
      _warmupTask = null;
      if (_active?.waitingForPreviousTurn != true) {
        _active?.finish(error, stack);
        _active = null;
      }
      _log('disconnected: $error');
      if (!connection.closing && !connection.opening) onUnexpectedClose?.call();
    }
    for (final pending in connection.pending.values) {
      pending.completeError(error, stack);
    }
    connection.pending.clear();
    if (!connection.ready.isCompleted) {
      connection.ready.completeError(error, stack);
    }
    if (!connection.opening) unawaited(_close(connection));
    if (unexpected) onDisconnected?.call(this, '$error');
  }

  Future<void> _close(_Connection connection, {bool graceful = false}) async {
    if (connection.closing) return connection.closed.future;
    connection.closing = true;
    connection.reminders?.cancel();
    try {
      final process = connection.process;
      if (process != null) {
        // The SDK answers `shutdown` before disposing the root runtime; the
        // response alone is not enough. Wait for the process to exit so
        // session writes can drain, then fall back to the hard kill below.
        // Broken or already-disconnected connections skip the graceful path.
        var shutdownAccepted = false;
        var exited = false;
        if (graceful && connection.failure == null) {
          try {
            await _call(
              connection,
              'shutdown',
              const {},
              timeout: closeTimeout,
            );
            shutdownAccepted = true;
          } catch (_) {
            // Older/custom kernels may not implement `shutdown`.
          }
        }
        if (shutdownAccepted) {
          try {
            await process.exitCode.timeout(closeTimeout);
            exited = true;
          } on TimeoutException {
            // A kernel that accepted shutdown but failed to exit still must
            // not keep the next model runtime from opening the same database.
          }
        }
        if (!exited && Platform.isWindows && !shutdownAccepted) {
          // Windows terminates a process immediately on kill(). The SDK handles EOF
          // and can still flush the last native turn when the RPC channel has failed.
          try {
            await process.stdin.close().timeout(
              const Duration(milliseconds: 500),
            );
            await process.exitCode.timeout(const Duration(milliseconds: 500));
            exited = true;
          } on Object {
            // A stalled/broken child still has the bounded kill path below.
          }
        }
        if (!exited) {
          process.kill();
          try {
            await process.exitCode.timeout(const Duration(seconds: 2));
          } on TimeoutException {
            process.kill(ProcessSignal.sigkill);
            await process.exitCode;
          }
        }
        try {
          await process.stdin.close();
        } on Object {
          // 退出后的断管错误已由连接失败通道处理。
        }
      }
      await connection.lines?.cancel();
      await connection.stderr?.cancel();
      await connection.frames.close();
    } finally {
      if (connection.modelKey case final key?) modelPool?.revoke(key);
      final launch = connection.roleLaunch;
      if (launch != null) {
        try {
          await launch.delete(recursive: true);
        } on FileSystemException {
          // A stale private launch directory is never used again.
        }
      }
      final endpoint = connection.dailyLifeEndpoint;
      if (endpoint != null) {
        try {
          await endpoint.delete();
        } on FileSystemException {
          // 插件停用或装配失败时不会写出端点。
        }
      }
      connection.closed.complete();
    }
  }

  Future<Map<String, dynamic>?> memoryArchive(
    Map<String, dynamic> params,
  ) async {
    final connection = _connection;
    final owner = chatPersonaId;
    if (owner == null ||
        owner != params['personaId'] ||
        dataMaintenance.locked ||
        !isConnected ||
        connection == null ||
        connection.closing) {
      return null;
    }
    final response = await _call(
      connection,
      'ondra/memory/archive',
      params,
      timeout: const Duration(seconds: 8),
      disconnectOnTimeout: false,
    );
    if (connection != _connection || owner != chatPersonaId) return null;
    return response.result;
  }

  @override
  Future<Map<String, dynamic>?> readPluginStatus({bool inspect = false}) async {
    final connection = _connection;
    if (!isConnected || connection == null) return null;
    try {
      final response = await _call(
        connection,
        'ondra/plugins/status',
        inspect ? const {'ondraInspect': true} : const {},
        timeout: const Duration(seconds: 2),
        disconnectOnTimeout: false,
      );
      return connection == _connection && !connection.closing
          ? response.result
          : null;
    } on Object {
      return null;
    }
  }

  Future<RpcFrame> _call(
    _Connection connection,
    String method,
    Map<String, dynamic> params, {
    Duration? timeout,
    bool disconnectOnTimeout = true,
  }) async {
    _checkConnection(connection);
    final process = connection.process;
    if (process == null) throw StateError('内核未连接');
    final id = _nextId++;
    final completer = Completer<RpcFrame>();
    connection.pending[id] = completer;
    try {
      // 先订阅 future，再写管道，避免同步写入失败遗留未处理的 completer。
      final limit = timeout ?? requestTimeout;
      final response = completer.future.timeout(
        limit,
        onTimeout: () {
          throw TimeoutException('内核请求超时（$method）', limit);
        },
      );
      try {
        process.stdin.writeln(RpcFrame.encodeRequest(id, method, params));
      } catch (error, stack) {
        _disconnect(connection, error, stack: stack);
      }
      final frame = await response;
      if (frame.error != null) {
        final message = frame.error!['message'] ?? '$method 失败';
        final code = frame.error!['code'];
        throw StateError('$message${code == null ? '' : '（$code）'}');
      }
      return frame;
    } on TimeoutException catch (error, stack) {
      if (disconnectOnTimeout) _disconnect(connection, error, stack: stack);
      rethrow;
    } finally {
      connection.pending.remove(id);
    }
  }
}

/// 从 stderr 尾部挑出最适合展示给用户的一行。
///
/// Node 的崩溃输出以版本横幅收尾（例如 `Node.js v26.13.1`），直接取
/// 最后一行会丢掉真正的原因。这里只做展示层筛选：不隐藏 stderr，
/// transport.log 仍保存完整尾部。
String? _errorDetail(List<String> lines) {
  for (final line in lines.reversed) {
    if (RegExp(
      r'^(Error|TypeError|ReferenceError|RangeError|SyntaxError|FATAL|Fatal|Unhandled|No usable|Bad state|内核|dsh:|node:|.*Error:)',
      caseSensitive: false,
    ).hasMatch(line)) {
      return line;
    }
  }
  return null;
}
