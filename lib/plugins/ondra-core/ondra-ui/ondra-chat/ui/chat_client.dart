import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier, ValueListenable, ValueNotifier;

import '../../../../../app/data_maintenance.dart';
import '../../../../../app/demo_flag.dart';
import '../../ondra-developer/ui/inspection.dart';
import '../../ondra-settings/ui/settings_client.dart';
import '../../ondra-settings/ui/notify.dart';
import 'speech_plan.dart';
import 'chat_history.dart';
import 'reply_window.dart';
import 'chat_history_store.dart';
import 'withdrawal_source_error.dart';

/// Read-only identity of a role's client, including while its process sleeps.
typedef DesktopChatScope = ({
  String id,
  String database,
  String emotionDatabase,
  bool original,
  Set<String> Function() sessions,
});

/// 对话客户端：右栏与 DSH 内核之间的唯一通道。
///
/// 界面只认三种东西：一条消息、一个「正在生成」状态、一条如实的原因。
/// **不猜内核的行为**：内核没起来就说没起来，不假装回一句话。
///
/// 传输层是接口（[DshTransport]），因为内核有两种接法：
/// - 本机 sidecar（`dsh --profile sdk-minimal`，stdio JSON-RPC）；
/// - 已运行实例的 Typert RPC（`/api`，官方桌面端走这条）。
/// 两种都由后续的 `ondra-dsh` 插件提供实现，右栏不需要知道是哪种。
class ChatClient extends ChangeNotifier {
  ChatClient({
    DshTransport? transport,
    SpeechSink? speaker,
    ChatHistoryStore? history,
    this.desktopScope,
    bool speakReplies = false,
  })  : _transport = transport ?? const UnavailableTransport(),
        _history = history ?? defaultChatHistoryStore(),
        _speaker = speaker ?? ChatSpeaker(),
        // 显式赋值而不是 initializing formal：字段是私有的，而私有字段不能做
        // 命名参数（Dart 的 `this._x` 只允许位置参数），所以这里保留这行
        // 写法并关掉那条 lint。
        // ignore: prefer_initializing_formals
        _speakReplies = speakReplies {
    _listenForProactive(_transport);
    _usageSub = _transport.usage.listen(_ingestUsage);
    // TEMP-DEMO：`?demo=1` 时铺一段演示对话，只为 README 截图。
    if (demoMode) _seedDemo();
  }

  // ── TEMP-DEMO 开始：演示对话 ──────────────────────────────────────────
  void _seedDemo() {
    final zh = !demoEnglish;
    void add(ChatRole role, String text) =>
        _messages.add(ChatMessage(role: role, text: text));
    add(
      ChatRole.user,
      zh ? '今天有点乱，说不上来哪里不对。' : 'Today felt messy. I can’t say what exactly is off.',
    );
    add(
      ChatRole.assistant,
      zh
          ? '那就先不说清楚。团子在干嘛？'
          : 'Then let’s not sort it out yet. What is Tangzi doing?',
    );
    add(
      ChatRole.user,
      zh ? '趴在键盘上，刚把杯子推下去了。' : 'Lying on the keyboard. Just pushed the cup off the desk.',
    );
    add(
      ChatRole.assistant,
      zh
          ? '第三次了。杯子我记着，猫不记。'
          : 'Third time. I keep count of the cup; the cat doesn’t.',
    );
    add(
      ChatRole.user,
      zh ? '你还记得我外婆吗。' : 'Do you still remember my grandmother?',
    );
    add(
      ChatRole.assistant,
      zh
          ? '记得。去年冬天，你只说过四次，每次都在很晚的时候。'
          : 'I do. Last winter. You’ve mentioned her four times, always late at night.',
    );
  }
  // ── TEMP-DEMO 结束 ───────────────────────────────────────────────────

  DshTransport _transport;
  final inspection = DeveloperJournal();

  InspectedTurn? inspectionFor(ChatMessage message) =>
      inspection.lookup(message._inspectionId);

  Future<Map<String, dynamic>?> readInspectionStatus() async {
    final current = _transport;
    if (!inspection.enabled || maintenance || updatingPersona ||
        current is! ObservableTransport) {
      return null;
    }
    final result = await (current as ObservableTransport).readPluginStatus(
      inspect: true,
    );
    return identical(current, _transport) && inspection.enabled ? result : null;
  }

  String? get sessionId {
    final current = _transport;
    return current is ResumableDshTransport
        ? (current as ResumableDshTransport).sessionId
        : null;
  }

  /// A completed reply is delivered once, independent of how many bubbles
  /// were streamed. The desktop inbox owns notifications and unread markers.
  void Function(String text, bool proactive)? onDelivery;
  void Function(String reason)? onSendFailure;
  final DesktopChatScope? desktopScope;
  String composerDraft = '';
  bool updatingPersona = false;

  Future<Map<String, dynamic>> dailyLife(Map<String, Object?> request) {
    if (maintenance || updatingPersona) {
      return Future.error(StateError('正在维护资料或更新人设，请稍后重试。'));
    }
    if (desktopScope != null && !identical(this, chatClient)) {
      return Future.error(StateError('角色已经切换，请重新打开生活表。'));
    }
    final transport = _transport;
    if (transport is DailyLifeTransport) {
      return (transport as DailyLifeTransport).dailyLife(request);
    }
    return Future.error(StateError('当前连接不支持每日生活'));
  }

  final List<ChatMessage> _messages = [];

  // ── 朗读（W10） ────────────────────────────────────────────────────────
  /// 朗读开关。默认**关**：开箱就说话会很吓人，开机即念也不是「默认安静」的口径。
  bool _speakReplies;
  bool get speakReplies => _speakReplies;
  set speakReplies(bool value) {
    if (_speakReplies == value) return;
    _speakReplies = value;
    if (!value) unawaited(_speaker.stop());
    notifyListeners();
  }

  final SpeechSink _speaker;

  // ── 历史落盘（W01 的前置能力） ──────────────────────────────────────────
  /// 逐条保存已提交的用户消息和已展示的回复。草稿和空占位不会写入历史。
  ChatHistoryStore _history;

  // 手机切回原对话时恢复本次运行的用量和待发内容。已发送的消息只从历史读。
  String? _historyOwner;
  Set<String> Function()? _historySessions;
  String? get historyPersonaId => desktopScope?.id ?? _historyOwner;
  Set<String> Function()? get historySessions =>
      desktopScope?.sessions ?? _historySessions;

  final _inactiveChats = <String, ({
    ChatUsage usage,
    List<ChatAttachment> attachments,
    List<SendDraft> queued,
    String? pendingId,
    SendDraft? failed,
  })>{};
  final _wipeRevision = ValueNotifier(0);
  ValueListenable<int> get wipeRevision => _wipeRevision;

  /// 这次读历史时丢掉了几行坏数据。界面可以据此说一句「有 N 行读不出来」。
  int _historyDropped = 0;
  int get historyDropped => _historyDropped;

  /// 历史是否已经读过。避免每次打开右栏都重读一遍（也避免把新消息冲掉）。
  bool _historyLoaded = false;
  Future<void>? _historyRestore;
  final _deliveries = <String>{};
  StreamSubscription<ChatHistoryRecord>? _proactiveSub;

  void _listenForProactive(DshTransport transport) {
    _proactiveSub?.cancel();
    _proactiveSub = null;
    if (transport is! ProactiveTransport) return;
    _proactiveSub = (transport as ProactiveTransport).proactiveMessages.listen((record) async {
      await restoreHistory();
      if (!identical(transport, _transport) || _proactiveSub == null) return;
      if (transport is ResumableDshTransport &&
          (transport as ResumableDshTransport).sessionId != record.sessionId) {
        return;
      }
      final id = record.deliveryId;
      if (id == null || !_deliveries.add(id)) return;
      for (final part in record.segments ?? [record.text]) {
        _messages.add(ChatMessage(role: ChatRole.assistant, text: part));
      }
      _hasCompletedTurn = true;
      inspection.note('收到主动消息', '${record.text.length} 字');
      onDelivery?.call(record.text, true);
      notifyListeners();
      lastPersist = _history.append([record]);
      await lastPersist;
    });
  }

  /// 历史写入按顺序执行。发送不等待磁盘，切换历史、关机和测试时可等待最后一次写入。
  Future<void>? lastPersist;

  /// 在旧连接退出之后，同时切换气泡记录和主动消息去重范围。
  /// 同一实例表示人设未变，改关系、称呼等均沿用当前对话。
  Future<void> usePersonaHistory(
    ChatHistoryStore? history, {
    String? personaId,
    Set<String> Function()? sessions,
    bool reload = false,
  }) async {
    if (history == null || (!reload && identical(history, _history))) {
      return restoreHistory();
    }
    if (_busy) throw StateError('当前回复尚未完成。');
    await _historyRestore;
    await lastPersist;
    if (_busy) throw StateError('当前回复尚未完成。');
    final previous = _historyOwner;
    if (reload || personaId == null) {
      // 备份恢复、迁移或清空后，不能把旧数据放回新的会话。
      _inactiveChats.clear();
    } else if (previous != null && previous != personaId) {
      _inactiveChats[previous] = (
        usage: _usage,
        attachments: List.of(_attachments),
        queued: List.of(_queued),
        pendingId: _pendingId,
        failed: _lastFailedDraft,
      );
    }
    inspection.clear();
    _historyOwner = personaId;
    _historySessions = personaId == null ? null : sessions;
    _history = history;
    _historyRestore = null;
    _historyLoaded = false;
    _historyDropped = 0;
    _deliveries.clear();
    _resetConversation();
    final saved = _inactiveChats.remove(personaId);
    if (saved != null) {
      _usage = saved.usage;
      _attachments.addAll(saved.attachments);
      _queued.addAll(saved.queued);
      _pendingId = saved.pendingId;
      _lastFailedDraft = saved.failed;
    }
    if (identical(this, chatClient)) _foregroundHistory.value = Object();
    await restoreHistory();
  }

  /// 从磁盘读回历史并铺到界面上。**幂等**：读过就不再读。
  ///
  /// 只在 `_messages` 为空时铺：用户可能已经在打字/发送了，这时候插入一堆
  /// 旧消息会把他正在看的那条顶走。
  Future<void> restoreHistory() => _historyRestore ??= _restoreHistory();

  Future<void> _restoreHistory() async {
    if (_historyLoaded) return;
    _historyLoaded = true;
    final loaded = await _history.load();
    _historyDropped = loaded.dropped;
    _deliveries.addAll(loaded.records.map((r) => r.deliveryId).whereType<String>());
    if (loaded.records.isEmpty || _messages.isNotEmpty) {
      notifyListeners();
      return;
    }
    final start = loaded.records.lastIndexWhere((record) => record.role == 'session');
    final outstanding = <String>{};
    for (final record in loaded.records.skip(start + 1)) {
      if (record.batchId case final id?) {
        if (record.role == 'user') {
          outstanding.add(id);
        } else {
          outstanding.remove(id);
        }
      }
      final role = switch (record.role) {
        'user' => ChatRole.user,
        'assistant' => ChatRole.assistant,
        _ => ChatRole.system,
      };
      // 分条回答按段落还原成多个气泡（W01）。粘成一段的话，用户看到的
      // 是一句没有停顿的长话，那不是他当时看到的。
      final segments = record.segments;
      if (role == ChatRole.assistant && segments != null && segments.length > 1) {
        for (final part in segments) {
          _messages.add(ChatMessage(role: role, text: part));
        }
      } else {
        _messages.add(ChatMessage(role: role, text: _displayText(record)));
      }
    }
    // Never replay an uncertain request on restart. It could already have
    // reached a paid model. Show the submitted messages with an explicit hint.
    outstanding.remove(_pendingId);
    if (outstanding.isNotEmpty) {
      _messages.add(ChatMessage(
        role: ChatRole.system, text: '上次有消息未收到回复，未自动重发。',
      ));
    }
    notifyListeners();
  }

  static String _displayText(ChatHistoryRecord row) =>
      row.attachmentNames.isEmpty ? row.text :
          [if (row.text.isNotEmpty) row.text, '[附件] ${row.attachmentNames.join('、')}'].join('\n');

  void _status(String batchId, String text) {
    _messages.add(ChatMessage(role: ChatRole.system, text: text));
    _saveStatus(batchId, text);
  }

  void _saveStatus(String batchId, String text) {
    lastPersist = _history.append([
      ChatHistoryRecord(
        role: 'system', text: text, batchId: batchId,
        at: DateTime.now().millisecondsSinceEpoch,
      ),
    ]);
  }

  String? _commitBubble(ChatMessage bubble, String batchId) {
    if (bubble.text.isEmpty || !bubble.streaming) return null;
    bubble.streaming = false;
    _delivered = true;
    final record = ChatHistoryRecord(
      role: 'assistant', text: bubble.text, batchId: batchId,
      at: DateTime.now().millisecondsSinceEpoch,
      localId: newChatRecordId(),
    );
    lastPersist = _history.append([record]);
    return record.localId;
  }

  /// 一条回答只念一次。分条回复、刷新、翻历史都在这里被挡住。
  final SpeechLedger _spoken = SpeechLedger();

  /// 轮次序号：只增不减，用来给每条回答一个稳定的去重键。
  int _turnSeq = 0;

  /// 已经念过几条（自检用）。
  int get spokenTurns => _spoken.length;
  bool _busy = false;

  // 等连发时内核还没有收到请求，需要从第一条发出起就让主动消息让路。
  void _setBusy(bool busy) {
    if (_busy == busy) return;
    _busy = busy;
    if (_transport case ProactiveTransport transport) {
      transport.setChatBusy(busy);
    }
  }

  /// 每次从空闲进入发送时换号。停止、重置或释放后旧回调不得再修改界面。
  /// 见 [_sendNow] 的说明。
  int _generation = 0;
  int _connectionGeneration = 0;
  int? _connectingGeneration;
  bool get connecting => _connectingGeneration == _connectionGeneration;

  String? _offlineReason;
  bool _withdrawalSourceUnavailable = false;
  bool _connected = false;
  bool get connected => _connected;

  void markDisconnected(String reason) {
    _connected = false;
    _offlineReason = reason;
    inspection.note('内核已断开', inspectionFailure(reason));
    notifyListeners();
  }
  bool get maintenance => dataMaintenance.locked;

  ChatUsage _usage = const ChatUsage();
  StreamSubscription<StepUsage>? _usageSub;

  /// 下一条消息要带上的附件（本机路径）。
  ///
  /// **不读文件内容**：这一层只记住「用户选了哪几个文件」，真正的读取、
  /// 分片、编码是内核那边的事。在 UI 层把几十兆的图片读成字节，
  /// 只会让点击的瞬间卡一下，而且那份字节没有任何人去用。
  final List<ChatAttachment> _attachments = [];

  List<ChatAttachment> get attachments => List.unmodifiable(_attachments);

  /// 尚未领回的失败提交。只有界面明确认领后才清空，
  /// 免得通知回调和界面重建各吞一次，最后草稿还是没了。
  SendDraft? _lastFailedDraft;

  /// 取出并清空失败草稿。返回 null 表示没有待恢复的内容。
  SendDraft? takeFailedDraft() {
    final draft = _lastFailedDraft;
    _lastFailedDraft = null;
    return draft;
  }

  final _queued = <SendDraft>[];
  ReplyWindow? _window;
  int _batchSequence = 0;
  String? _pendingId;
  String? _activeId;
  bool _delivered = false;

  /// 批次编号 → 这一批里各条用户本地记录的编号，按展示顺序。
  ///
  /// 连发时多条本地记录会被合并成**一次** `session/prompt`，所以一个内核
  /// 用户编号要对上多条本地记录（一对多）。编号在收到回执后才落盘关联。
  final _batchUserLocalIds = <String, List<String>>{};

  List<String> get queued =>
      List.unmodifiable(_queued.map((item) => item.text));

  /// 首轮超过这个时间还没出字时，界面改用可解释的等待文案。
  static const firstTurnPreparationDelay = Duration(seconds: 5);
  static const preparingModelText = '正在准备模型（首次约 30 秒，之后几乎即时）';

  Timer? _firstTurnHintTimer;
  bool _hasCompletedTurn = false;

  /// 当前会话是否已经成功完成过一轮。首轮等待文案只在这之前出现。
  bool get hasCompletedTurn => _hasCompletedTurn;


  /// 挂上一个附件。同一个路径不重复挂。
  void attach(ChatAttachment a) {
    if (_attachments.any((e) => e.path == a.path)) return;
    _attachments.add(a);
    notifyListeners();
  }

  void detach(String path) {
    final before = _attachments.length;
    _attachments.removeWhere((e) => e.path == path);
    if (_attachments.length != before) notifyListeners();
  }

  void clearAttachments() {
    if (_attachments.isEmpty) return;
    _attachments.clear();
    notifyListeners();
  }

  /// 会话累计用量。内核没报过一项就是「未知」，界面据此显示 `—`。
  ChatUsage get usage => _usage;

  List<ChatMessage> get messages => List.unmodifiable(_messages);
  bool get busy => _busy;

  /// 内核不可用的原因。非空时右栏显示一条系统提示，而不是空转。
  String? get offlineReason => _offlineReason;
  bool get withdrawalSourceUnavailable => _withdrawalSourceUnavailable;

  bool get hasConversation => _messages.isNotEmpty;

  /// 空闲时内核也可能退出，此时没有正在等待结果的 send 或 connect。
  void onTransportDisconnected(DshTransport source, String reason) {
    if (!identical(_transport, source) || !_connected || source.isConnected) {
      return;
    }
    _connected = false;
    _offlineReason = reason;
    inspection.note('内核已断开', inspectionFailure(reason));
    notifyListeners();
  }

  /// 换传输层（装配时调用）。接上内核后调用方只需传一个实现进来。
  void useTransport(DshTransport transport) {
    if (identical(_transport, transport)) return;
    stop();
    _usageSub?.cancel();
    _transport = transport;
    _listenForProactive(transport);
    _withdrawalSourceUnavailable = false;
    // 换传输层意味着不再持有刚才那条连接。否则卸载后状态页仍读到
    // 「内核在线」，而界面上已经没有任何通道能真的说话。
    _connected = false;
    // 用量与文本走两条流：文本是「这一轮说了什么」，用量是「内核记了多少账」。
    // 合成一条会让 ChatClient 的 send 循环多一种元素类型，而这两件事的
    // 生命周期并不一致——用量在 turn/end 之后还可能补一条。
    _usageSub = transport.usage.listen(_ingestUsage);
    notifyListeners();
  }

  /// 吃一步的记账：总量的加法、命中率的除法都在这里，界面不做算术。
  void _ingestUsage(StepUsage step) {
    final tokens = step.tokens;
    final prompt = tokens.promptTokens;
    final seconds =
        step.elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    _usage = ChatUsage(
      tps: seconds > 0 && tokens.outputTokens > 0
          ? tokens.outputTokens / seconds
          : _usage.tps,
      totalTokens: _usage.totalTokens + tokens.billedTokens,
      // 只要这一轮有输入就重算命中率；没有输入（极少）就沿用上一次。
      cacheHit: prompt > 0 ? tokens.cacheReadTokens / prompt : _usage.cacheHit,
      contextTokens: prompt > 0 ? prompt : _usage.contextTokens,
    );
    notifyListeners();
  }

  /// 新会话时把累计清零：用量是「这次对话」的成本，不是终身账本。
  void resetUsage() {
    _usage = const ChatUsage();
    notifyListeners();
  }

  Future<void> connect({bool duringMaintenance = false}) async {
    if (dataMaintenance.locked && !duringMaintenance) return;
    final generation = ++_connectionGeneration;
    _connectingGeneration = generation;
    final clock = inspection.enabled ? (Stopwatch()..start()) : null;
    inspection.note('开始连接内核');
    notifyListeners();
    try {
      await _transport.connect();
      if (generation != _connectionGeneration) return;
      _connected = true;
      // 内核进程能握手不等于聊天可用。模型配置失败（缺密钥、路由未注册）
      // 时必须明确离线，否则发送按钮亮着但每句话都失败——旧版本这里把
      // 进程在线误当成会话在线。
      final modelError = _transport.modelConfigError;
      if (modelError != null && modelError.trim().isNotEmpty) {
        _connected = false;
      }
      // 连接成功后允许设置层做启动同步（首次启动 profile 刚 seed 完的场景）。
      settingsClient.markConnected();
      _offlineReason = modelError;
    } catch (e) {
      if (generation != _connectionGeneration) return;
      _connected = false;
      _offlineReason = '$e';
    }
    _connectingGeneration = null;
    if (clock != null) {
      inspection.note(
        _connected ? '内核已就绪' : '内核连接失败',
        '${clock.elapsedMilliseconds} ms',
      );
    }
    notifyListeners();
  }

  /// Only activity crosses the composer boundary. Never read an unsent draft.
  void typing() => _window?.activity();

  bool get hasPausedSubmissions => !_busy && _queued.isNotEmpty;

  /// Show and journal each submission immediately. A single owner drains this
  /// client's batches, even when focus moves to another character.
  Future<SendOutcome> send(
    String text, {
    ReplyWait wait = ReplyWait.immediate,
  }) async {
    if (updatingPersona) return SendOutcome.rejected;
    if (dataMaintenance.locked) {
      _offlineReason = '数据维护期间暂停发送，完成后可重试；输入与附件未清除。';
      notifyListeners();
      return SendOutcome.rejected;
    }
    final trimmed = text.trim();
    if (trimmed.isEmpty && _attachments.isEmpty) return SendOutcome.ignored;
    final now = DateTime.now();
    final draft = SendDraft(
      text: trimmed,
      attachments: List.unmodifiable(_attachments),
      sentAt: now.millisecondsSinceEpoch,
    );
    _attachments.clear();
    _queued.add(draft);
    final batchId = _pendingId ??=
        '${now.microsecondsSinceEpoch}-${++_batchSequence}';
    if (_window == null) {
      _window = ReplyWindow(wait);
    } else {
      _window!.activity();
    }
    final record = ChatHistoryRecord(
      role: 'user',
      text: trimmed,
      at: draft.sentAt!,
      batchId: batchId,
      localId: newChatRecordId(),
      sessionId: sessionId,
      attachmentNames: draft.attachments.map((a) => a.name).toList(),
    );
    (_batchUserLocalIds[batchId] ??= <String>[]).add(record.localId!);
    // Keep the empty typing indicator at the end. Once text is visible its
    // position is final, even between two bubbles of the same answer.
    final last = _messages.lastOrNull;
    final insertBefore = last != null && last.streaming && last.text.isEmpty;
    _messages.insert(
      _messages.length - (insertBefore ? 1 : 0),
      ChatMessage(role: ChatRole.user, text: _displayText(record)),
    );
    lastPersist = _history.append([record]);
    if (_busy) {
      notifyListeners();
      return SendOutcome.queued;
    }
    _setBusy(true);
    final gen = ++_generation;
    var outcome = SendOutcome.sent;
    try {
      while (gen == _generation && _queued.isNotEmpty) {
        final window = _window!;
        if (window.waiting != null) notifyListeners();
        while (window.waiting != null) {
          await window.waiting;
        }
        if (gen != _generation) return SendOutcome.stopped;
        _cancelWindow();
        if (updatingPersona || dataMaintenance.locked) {
          // 这一批不再发送：连同它的用户编号暂存一起摘掉，否则批次索引会常驻。
          _batchUserLocalIds.remove(batchId);
          _recoverPending();
          return SendOutcome.rejected;
        }
        final batch = List<SendDraft>.unmodifiable(_queued);
        _queued.clear();
        final id = _pendingId!;
        _pendingId = null;
        _activeId = id;
        _delivered = false;
        final result = await _sendNow(batch, id, gen);
        if (gen != _generation) return SendOutcome.stopped;
        if (result == SendOutcome.failed) outcome = result;
      }
      return gen == _generation ? outcome : SendOutcome.stopped;
    } finally {
      if (gen == _generation) {
        _setBusy(false);
        notifyListeners();
      }
    }
  }

  void _recoverPending() {
    _lastFailedDraft = SendDraft.combine([?_lastFailedDraft, ..._queued]);
    _status(_pendingId!, '发送已暂停，原消息已保留。');
    _queued.clear();
    _pendingId = null;
  }

  Future<SendOutcome> _sendNow(List<SendDraft> batch, String batchId, int gen) async {
    bool stale() => gen != _generation;
    final draft = SendDraft.combine(batch);
    final trimmed = draft.text;
    final attachments = draft.attachments;
    final reply = ChatMessage(
      role: ChatRole.assistant,
      text: '',
      streaming: true,
    );
    _messages.add(reply);
    // 每条回答领一个轮次号：朗读去重靠它（分条回复会把同一条送进来多次）。
    final observed = inspection.begin(trimmed.length, attachments.length);
    _turnSeq += 1;
    if (!_hasCompletedTurn) {
      _firstTurnHintTimer?.cancel();
      _firstTurnHintTimer = Timer(firstTurnPreparationDelay, () {
        if (stale() || !reply.streaming || reply.text.isNotEmpty) return;
        reply.placeholder = preparingModelText;
        notifyListeners();
      });
    }
    notifyListeners();

    // 失败时只撤掉尚未确认的增量。
    var answered = false;
    final bubbles = <int, ChatMessage>{0: reply};
    // 本轮已提交的助手气泡本地编号，按提交顺序。收尾时按这个顺序把内核
    // 助手编号落到气泡上；两边对不上就整轮不写关联。
    final committedAssistantLocalIds = <String>[];
    try {
      // 段号 → 气泡。第 0 段就是 `reply` 本身，所以「内核不分条」时
      // 走的是完全一样的路径（`bubbles` 里只有一项）。
      if (stale()) return SendOutcome.stopped;
      var totalChars = 0;
      // 能力探测：内核分条时按段收，否则整段当第 0 段（旧行为一模一样）。
      // 显式转型而不是 `is` 提升：`DshTransport` 与 `SegmentedTransport` 没有
      // 继承关系，Dart 不会为此做类型提升。
      final seg = _transport is SegmentedTransport
          ? _transport as SegmentedTransport
          : null;
      final transport = _transport;
      final Stream<ChatChunk> segmented;
      if (transport is BatchTransport) {
        segmented = (transport as BatchTransport).sendBatch(
          batch,
          inspection: observed,
          confirmBubbles: true,
        );
      } else if (observed != null && seg is ObservableTransport) {
        segmented = (seg as ObservableTransport).sendObserved(trimmed, attachments, observed);
      } else if (seg != null) {
        segmented = seg.sendChunked(trimmed, attachments: attachments);
      } else {
        segmented = transport.send(trimmed, attachments: attachments)
            .map((chunk) => ChatChunk(segment: 0, text: chunk));
      }
      await for (final chunk in segmented) {
        if (stale()) return SendOutcome.stopped;
        final text = chunk.text;
        if (text.isEmpty) {
          // 空块只可能是心跳/占位：不动气泡，但仍要把「已经在出字了」的信号传下去，
          // 否则等待文案会一直挂着。
          continue;
        }
        observed?.firstOutput();
        var bubble = bubbles[chunk.segment];
        if (bubble == null) {
          // 完整回复的各段可能在同一帧到达，依次显示才能看出是连续发来的消息。
          final timing = _transport;
          final gap = timing is ChatBubbleTiming
              ? (timing as ChatBubbleTiming).gapBeforeBubble
              : const Duration(milliseconds: 300);
          await Future<void>.delayed(gap);
          if (stale()) return SendOutcome.stopped;
          // 新段：建新气泡。位置在最后，顺序就是段序。
          bubble = ChatMessage(role: ChatRole.assistant, text: '', streaming: true);
          _messages.add(bubble);
          bubbles[chunk.segment] = bubble;
        }
        bubble.placeholder = null;
        if (chunk.replace) {
          totalChars -= bubble.text.length;
          bubble.text = text;
        } else {
          bubble.text += text;
        }
        totalChars += text.length;
        // A listener may synchronously stop the turn as soon as this is visible.
        chunk.onDisplayed?.call();
        if (chunk.committed) {
          final localId = _commitBubble(bubble, batchId);
          if (localId != null) committedAssistantLocalIds.add(localId);
        }
        notifyListeners();
      }
      if (stale()) return SendOutcome.stopped;
      _messages.removeWhere((m) => bubbles.containsValue(m) && m.text.isEmpty);
      final modelError = _transport.modelConfigError;
      _connected = modelError == null || modelError.trim().isEmpty;
      // 连接成功后允许设置层做启动同步（首次启动 profile 刚 seed 完的场景）。
      settingsClient.markConnected();
      _offlineReason = modelError;
      if (!_connected) {
        throw StateError(modelError!);
      }
      answered = true;
      _hasCompletedTurn = true;
      if (totalChars == 0) {
        _hasCompletedTurn = false;
        // 分条时正文可能全在后面的段里，所以空判断要看整轮字数，不能只看第 0 段。
        for (final bubble in bubbles.values) {
          _messages.remove(bubble);
        }
        answered = false;
        _messages.add(
          ChatMessage(
            role: ChatRole.system,
            text: _offlineReason ?? '内核没有返回内容',
          ).._inspectionId = observed?.id,
        );
        observed?.finish('未收到回复', reason: '内核没有返回正文');
        return SendOutcome.failed;
      }
      for (final bubble in bubbles.values) {
        final localId = _commitBubble(bubble, batchId);
        if (localId != null) committedAssistantLocalIds.add(localId);
      }
      if (!stale()) {
        _withdrawalSourceUnavailable = false;
        // 回答完成时说一句。只在「回到了别的事上」才有意义——
        // 用户正盯着这一屏时，通知是多余的；但这里拿不到窗口焦点，
        // 所以交给通知中心去合并（同一应用连发会被折叠成一条）。
        //
        // 只在**正常有回答**时发：空回答与报错下面各有自己的分支。
        if (onDelivery case final deliver?) {
          deliver(_preview(reply.text), false);
        } else {
          OndraNotify.tell('空谷回你了', _preview(reply.text));
        }
      }
      // 朗读（W10）：**在正常有回答、且这一轮没被顶掉的路径上**才念。
      //
      // 位置和「通知」一样刻意：空回答与报错各有自己的分支，走到这里说明
      // 真的有一句话可以念。`unawaited` 是因为念不念都不该拖住发送结果——
      // 平台排一次 speak 要走进程间通信，等它会让气泡停在「发送中」。
      final answer = bubbles.values.map((bubble) => bubble.text).join('\n\n');
      unawaited(_maybeSpeak(answer));
      // Associate a multi-bubble reply only once. The handle carries no
      // text and is not part of the stored conversation or model history.
      if (observed != null) {
        bubbles.values.last._inspectionId = observed.id;
        observed.finish('回复完成', chars: totalChars, segments: bubbles.length);
      }
      return SendOutcome.sent;
    } catch (e) {
      if (stale()) return SendOutcome.stopped;
      answered = false;
      // 一轮模型/网络异常不等于内核断线。把它同时写进离线原因和
      // 聊天记录会让同一条错误显示两遍，还给出不该有的「重连」。
      // 只有传输层明确报告连接断开时才更新在线状态；同一条连接错误
      // 已经在传输层通知过，不再往聊天记录里塞第二份。
      if (observed != null) {
        observed.finish('回复失败', reason: inspectionFailure(e));
      }
      final disconnected = !_transport.isConnected;
      if (disconnected) {
        _connected = false;
        _offlineReason = '$e';
      }
      if (e is WithdrawalSourceUnavailable) {
        _withdrawalSourceUnavailable = true;
      } else if (disconnected || (_offlineReason ?? '') != '$e') {
        _messages.add(
          ChatMessage(role: ChatRole.system, text: '$e')
            .._inspectionId = observed?.id,
        );
      }
      // 出错也要说：用户可能已经切走了，回来只看到一条红色的系统消息
      // 而不知道是几分钟前就发生了。
      if (onSendFailure case final failed?) {
        failed('$e');
      } else {
        OndraNotify.tell('这一轮没走通', '$e');
      }
      return SendOutcome.failed;
    } finally {
      if (!stale()) {
        _firstTurnHintTimer?.cancel();
        _firstTurnHintTimer = null;
        _activeId = null;
        if (!answered) {
          _messages.removeWhere((m) => bubbles.containsValue(m) && m.streaming);
          // Keep the original submission visible and recover the draft only
          // when none of the reply was delivered. Never store transport errors.
          if (!_delivered) {
            _lastFailedDraft = _lastFailedDraft == null
                ? draft
                : SendDraft.combine([_lastFailedDraft!, draft]);
            _saveStatus(batchId, '上次未收到回复，未自动重发。');
          }
        }
        // 编号只在「这一轮仍然是当前轮」时落盘：被顶掉的旧轮如果这时候去读
        // 传输层的编号，拿到的已经是新轮的了。
        await _persistKernelLinks(batchId, committedAssistantLocalIds);
        notifyListeners();
      } else {
        // 被顶掉的旧轮也要把这一批的用户编号从暂存里摘掉，否则连发/打断积累
        // 会留下永不释放的批次索引。
        _batchUserLocalIds.remove(batchId);
      }
    }
  }

  /// 把本轮拿到的内核编号落到关联文件。**缺证不写**：
  ///
  /// - 传输层不报告编号、或用户回执还没到 → 用户编号为空，不写；
  /// - 助手编号的块数与本轮实际提交的气泡数对不上 → 整轮不写助手关联。
  ///
  /// 绝不用正文、也绝不按到达顺序去「猜」一条编号属于哪条本地记录。
  Future<void> _persistKernelLinks(
    String batchId,
    List<String> assistantLocalIds,
  ) async {
    // 先摘掉这一批的用户编号暂存：无论后面缺不缺证据，都不能把批次索引留在
    // 内存里越积越多。
    final userLocalIds = _batchUserLocalIds.remove(batchId) ?? const <String>[];
    final transport = _transport;
    if (transport is! KernelNumberedTransport) return;
    final numbered = transport as KernelNumberedTransport;
    // 会话编号是关联的定位键之一：拿不到就不写，避免把编号落成孤儿。
    final session = sessionId;
    if (session == null || session.isEmpty) return;
    final at = DateTime.now().millisecondsSinceEpoch;
    final links = <ChatKernelLink>[];
    final promptId = numbered.promptKernelId;
    if (promptId != null && promptId.isNotEmpty) {
      for (final localId in userLocalIds) {
        links.add(ChatKernelLink(
          sessionId: session,
          role: 'user',
          kind: 'prompt',
          part: 0,
          kernelId: promptId,
          localId: localId,
          batchId: batchId,
          at: at,
        ));
      }
    }
    final messages = numbered.assistantKernelMessages;
    final blocks = messages.fold<int>(0, (sum, message) => sum + message.blocks);
    if (messages.isNotEmpty && blocks == assistantLocalIds.length) {
      var index = 0;
      // 逐条内核消息按**自己的边界**落段：每条消息消耗它自己块数的本地编号，
      // 缺编号的消息也照样消耗（写 0 条关联）。这样缺号位置不会被挤给邻条，
      // 也不做整轮等数配对。
      for (final message in messages) {
        final kernelId = message.kernelId;
        for (var part = 0; part < message.blocks; part++) {
          final localId = assistantLocalIds[index++];
          if (kernelId == null) continue;
          links.add(ChatKernelLink(
            sessionId: session,
            role: 'assistant',
            kind: 'message',
            part: part,
            kernelId: kernelId,
            localId: localId,
            batchId: batchId,
            at: at,
          ));
        }
      }
    }
    if (links.isEmpty) return;
    lastPersist = _history.appendKernelLinks(links);
  }

  /// 通知横幅里的正文摘要。
  ///
  /// 取前 60 个字并把换行压成空格：通知横幅只有一行多一点的位置，
  /// 整段回答塞进去会被系统截断成「前半句…」，那个省略号的位置不是我们
  /// 决定的，看起来像生成中断了。这里自己截，至少断在顺眼的地方。
  static String _preview(String text) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (flat.length <= 60) return flat;
    return '${flat.substring(0, 60)}…';
  }

  /// 念一条回答（W10）。**永不抛错**。
  ///
  /// 三道闸：
  /// 1. 开关关着 → 不念（也不再往下算计划）；
  /// 2. 这一轮已经念过 → 不念（分条回复会把同一条回答送进来好几次）；
  /// 3. 计划为空（纯空白 / 只有换行）→ 不念。
  ///
  /// 去重键用「轮次序号」而不是正文哈希：同一句话在不同轮次是两次真实的表达，
  /// 用正文哈希会把第二次也吞掉——那正好是用户最想要它念的场合。
  Future<void> _maybeSpeak(String answer) async {
    if (!_speakReplies) return;
    final paragraphs = planSpeech(answer, enabled: _speakReplies);
    if (paragraphs.isEmpty) return;
    final key = 'turn-$_turnSeq';
    if (!_spoken.claim(key)) return;
    // 计划里的段落合成**一次** speak：多次调用会被平台排成队列，
    // 用户按停止只能停掉当前那句，后面几句照样念出来。
    final ok = await _speaker.speak(joinSpeech(paragraphs));
    if (!ok) {
      // 没念成要把键还回去：否则这一轮之后再也不会尝试，
      // 而用户只看到「开了朗读却没声音」，且找不到原因。
      _spoken.forget(key);
    }
  }

  void _cancelWindow() {
    _window?.close();
    _window = null;
  }

  void _endDelivery() {
    inspection.interrupt();
    _generation++;
    _connectionGeneration++;
    _firstTurnHintTimer?.cancel();
    _firstTurnHintTimer = null;
    _cancelWindow();
    _setBusy(false);
    final id = _activeId;
    _activeId = null;
    if (id != null) {
      // Never remove a bubble that someone could have read.
      for (final message in _messages.where((m) => m.streaming)) {
        _commitBubble(message, id);
      }
      _messages.removeWhere((m) => m.streaming && m.text.isEmpty);
      if (!_delivered) _status(id, '已停止回复。');
    } else if (_queued.isNotEmpty) {
      // Stopped during the initial quiet period. Do not send this batch later.
      _status(_pendingId!, '已停止，未请求回复。');
      _queued.clear();
      _pendingId = null;
    }
  }

  void stop() {
    _endDelivery();
    _transport.stop();
    notifyListeners();
  }

  /// 维护锁已阻止新消息。安卓保留正在生成的回复，空闲时交由紧接着的
  /// closeTransport 正常关闭内核，让会话落盘。未就绪的握手仍可直接取消。
  Future<void> pauseKernel({bool graceful = false}) async {
    if (graceful && _busy) {
      throw StateError('请等当前回复结束后再操作，未更改数据。');
    }
    _endDelivery();
    inspection.note('暂停内核');
    if (!graceful) _transport.dispose();
    _transport.stop();
    _connected = false;
    _offlineReason = null;
    notifyListeners();
  }

  /// 数据维护写入前等待当前内核进程真正退出，并等待界面历史写完。
  Future<void> closeTransport() async {
    if (_busy) stop();
    await _transport.close();
    await lastPersist;
    if (_connected) {
      _connected = false;
      notifyListeners();
    }
  }

  // 重连与首次连接使用同一套模型就绪检查，失败时保留待重载标记。
  Future<void> resumeKernel() => connect(duringMaintenance: true);

  @override
  void dispose() {
    _generation += 1;
    _cancelWindow();
    _connectionGeneration += 1;
    _firstTurnHintTimer?.cancel();
    _usageSub?.cancel();
    _proactiveSub?.cancel();
    _proactiveSub = null;
    _transport.dispose();
    _transport.stop();
    inspection.dispose();
    _wipeRevision.dispose();
    super.dispose();
  }

  void clear() {
    if (_busy) stop();
    _queued.clear();
    _pendingId = null;
    inspection.clear();
    _firstTurnHintTimer?.cancel();
    _firstTurnHintTimer = null;
    _hasCompletedTurn = false;
    _messages.clear();
    notifyListeners();
  }

  /// 连磁盘上的历史一起清掉（隐私操作走这条）。
  Future<void> clearHistory() async {
    clear();
    _transport.resetSession();
    await lastPersist;
    await _history.clear();
    _deliveries.clear();
    _historyLoaded = true;
    _historyDropped = 0;
    notifyListeners();
  }

  /// 磁盘清空已提交。即使后续重连失败，也不能在后台页面留下旧消息和草稿。
  void discardAfterWipe() {
    _generation++;
    _setBusy(false);
    inspection.clear();
    _inactiveChats.clear();
    _deliveries.clear();
    _historyDropped = 0;
    _resetConversation();
    _wipeRevision.value++;
    if (identical(this, chatClient)) _foregroundHistory.value = Object();
    notifyListeners();
  }

  void _resetConversation() {
    composerDraft = '';
    _firstTurnHintTimer?.cancel();
    _firstTurnHintTimer = null;
    _hasCompletedTurn = false;
    _cancelWindow();
    _queued.clear();
    _pendingId = null;
    _activeId = null;
    _lastFailedDraft = null;
    _attachments.clear();
    _messages.clear();
    _usage = const ChatUsage();
  }

  /// 新建一轮对话：清掉消息、把用量归零。
  ///
  /// 「新建对话」与 [clear] 的区别在**语义**而不是实现：
  /// - [clear] 是「把这一屏清掉」（历史页选中另一条会话时用）；
  /// - [newConversation] 是「开始新的一轮」（表头那颗按钮）。
  ///
  /// 现在两者的动作一样，但分成两个名字，是因为将来接上内核之后
  /// 「新建」还要多做一件事——向内核发 `session/new` 拿到新的会话 id，
  /// 再把这屏挂到那个 id 上。把两个动作合在一个方法里，那天就得在
  /// 所有 `clear()` 的调用点上判断「这次是不是真的新建」。
  Future<void> newConversation() async {
    // 正在生成时先停：留着一条永远不结束的 streaming 消息，
    // 界面会一直显示「正在输入」，而内核那边这一轮已经没人接了。
    if (_busy) stop();
    inspection.arm(false);
    inspection.note('新建对话');
    _resetConversation();
    // 换掉内核会话：内核按 sessionId 建会话，「新建」就是换一个 id，
    // 上下文从这一句起真正归零。之前只调 connect——已连接时它直接返回，
    // 界面像新会话，内核还在原来的上下文里续写。
    // 先换会话再通知：记忆弹窗等监听者收到通知时要能读到新的 sessionId。
    _transport.resetSession();
    notifyListeners();
    await _history.append([
      ChatHistoryRecord(role: 'session', text: '', at: DateTime.now().millisecondsSinceEpoch),
    ]);
  }
}

enum ChatRole { user, assistant, system }

/// 一次提交的结果。UI 不再靠「busy 变了没」猜发送成没成。
enum SendOutcome {
  sent,
  queued,
  failed,
  rejected,
  ignored,
  stopped,
}

/// One prompt, preserving message boundaries for images, receipt times and replay.
abstract interface class BatchTransport {
  Stream<ChatChunk> sendBatch(
    List<SendDraft> messages, {
    InspectedTurn? inspection,
    bool confirmBubbles = false,
  });
}

class SendDraft {
  const SendDraft({required this.text, required this.attachments, this.sentAt});

  final String text;
  final List<ChatAttachment> attachments;
  final int? sentAt;

  static SendDraft combine(Iterable<SendDraft> messages) => SendDraft(
    text: messages.map((m) => m.text).where((s) => s.isNotEmpty).join('\n'),
    attachments: messages.expand((m) => m.attachments).toList(),
  );
}

/// 一次对话里挂上的附件。
///
/// 只存路径与显示名，不存内容。名字抽出来是因为界面上要显示「图.png」，
/// 而路径可能是 `/Users/…/Downloads/图.png`——在 280 宽的右栏里，
/// 路径会把整行撑爆，用户反而认不出是哪个文件。
class ChatAttachment {
  const ChatAttachment({required this.path, required this.name});

  /// 本机绝对路径。
  final String path;

  /// 文件名（路径的最后一段）。
  final String name;

  factory ChatAttachment.fromPath(String path) {
    final normalized = path.replaceAll(r'\', '/');
    final i = normalized.lastIndexOf('/');
    return ChatAttachment(
      path: path,
      name: i < 0 ? normalized : normalized.substring(i + 1),
    );
  }

  /// 发送时的 MIME 类型；认不出的扩展名返回 null。
  ///
  /// 内核的 `session/prompt` 只收图片块（`{type:'image', data, mimeType}`），
  /// 其他文件类型没有对应的传输形态——所以界面只让选图片。
  String? get mimeType {
    final lower = name.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return null;
  }

  bool get isImage => mimeType != null;
}

/// 一条消息。[streaming] 为真时界面显示一个正在生成的占位。
/// 一块流式内容：**属于哪一段** + 这段的增量正文（W01）。
///
/// 段号由内核给（节奏插件按句子切），窗口只负责「新段建新气泡、同段追加」。
/// 段号必须由内核给而不是窗口自己数换行：一条回答里本来就有换行，
/// 窗口猜出来的段界与模型实际的分句不可能一致。
class ChatChunk {
  const ChatChunk({
    required this.segment,
    required this.text,
    this.replace = false,
    this.committed = false,
    this.onDisplayed,
  });

  /// 段序号，从 0 开始。同一段的所有块按到达顺序追加。
  final int segment;

  final String text;

  /// 这段是**重发**（比如上一次断在半句）：用它覆盖已经显示的内容，
  /// 而不是接着往后追加——否则用户会看到「说到一半又从头说一遍」。
  final bool replace;

  /// A complete bubble, ready to journal when displayed.
  final bool committed;

  /// Only offered to consumers that can confirm an individual visible bubble.
  final void Function()? onDisplayed;

  @override
  String toString() => 'ChatChunk($segment, ${text.length} 字${replace ? ', replace' : ''})';
}

/// Each committed assistant text block is a bubble. Keep numbering across tool
/// steps in the same turn so later messages cannot overwrite an earlier bubble.
class ChatChunkSequence {
  var _segment = 0;

  List<ChatChunk> split(List<String> blocks, {void Function()? onDisplayed}) => [
    for (final text in blocks)
      if (text.trim().isNotEmpty)
        ChatChunk(
          segment: _segment++,
          text: blocks.length == 1 && onDisplayed == null ? text : text.trim(),
          committed: true,
          onDisplayed: onDisplayed,
        ),
  ];
}

class ChatMessage {
  ChatMessage({
    required this.role,
    required this.text,
    this.streaming = false,
    this.placeholder,
  });

  final ChatRole role;
  Object? _inspectionId;
  String text;
  bool streaming;

  /// 流式气泡还没收到正文时显示的等待文案；null 时用省略号。
  String? placeholder;
}

/// 内核传输层。
///
/// `send` 返回增量文本流——内核是流式的，接口也必须是流式的，
/// 否则「接入」之后还得再改一次界面。
/// 支持分条的传输层（可选能力）。
///
/// ## 为什么是独立接口，不是 `DshTransport` 上的方法
///
/// `DshTransport` 被五个实现类和十几个测试假件 `implements`——往它上面加成员，
/// 所有实现立刻编译不过，而「内核不分条」本来是**合法**的降级状态。
/// 独立接口让分条成为能力探测：实现了就按段收，没实现就整段收。
abstract interface class SegmentedTransport {
  /// 带段号的流。同一段的所有块按到达顺序追加；`replace` 表示重发覆盖。
  Stream<ChatChunk> sendChunked(
    String text, {
    List<ChatAttachment> attachments,
  });
}

/// Optional capability. Other transports keep their original send path.
abstract interface class ObservableTransport {
  Future<Map<String, dynamic>?> readPluginStatus({bool inspect = false});
  Stream<ChatChunk> sendObserved(
    String text,
    List<ChatAttachment> attachments,
    InspectedTurn inspection,
  );
}

/// 传输层能报告本轮内核消息编号（原生 ID）。
///
/// 未实现该接口、或内核没有给出编号时，界面层**不写关联**——缺证不猜。
/// 只读、不改发送与过滤行为：编号只是被带回界面层，不参与消息正文。
abstract interface class KernelNumberedTransport {
  /// 本轮 `session/prompt` 回执里的用户消息编号；未确认时为 null。
  String? get promptKernelId;

  /// 本轮按事件顺序出现的助手消息：内核编号（可能为 null）+ 该条消息的**可显示**块数。
  ///
  /// 只含确认属于本轮的消息。`kernelId` 为 null 表示这条消息没有原生编号
  /// （旧/混合内核）；它同样入列——界面层按每条消息自己的块数消耗对应数量的
  /// 本地气泡，缺编号的消息只消耗槽位、不写关联，后面的编号不会前移认到邻条。
  /// 总数与已提交气泡数对不上时界面层整轮不写关联，不猜。
  List<({String? kernelId, int blocks})> get assistantKernelMessages;
}

abstract interface class ChatBubbleTiming {
  Duration get gapBeforeBubble;
}

abstract interface class DailyLifeTransport {
  Future<Map<String, dynamic>> dailyLife(Map<String, Object?> request);
}

abstract class DshTransport {
  Future<void> connect();

  /// 发一句话。附件是这一条消息要带的图片（本机路径与文件名），
  /// 传输层负责把它读成内核认的 contentBlocks；不支持附件的实现忽略它。
  Stream<String> send(
    String text, {
    List<ChatAttachment> attachments = const [],
  });

  /// 丢掉当前会话，下一次 [send] 用新会话。内核按 sessionId 建会话，
  /// 「新建对话」就是换一个 id——不需要新进程。
  void resetSession() {}

  void stop();

  /// 彻底关停：杀掉内核进程并释放资源。只在应用退出/测试收尾时调用——
  /// [stop] 现在只中断当前轮，连接与进程保留（审查第 9 项）。
  void dispose() {}

  /// 可等待的彻底关停。维护操作用它确认子进程退出；不支持的传输层留空。
  Future<void> close() async => dispose();

  /// 本次连接的模型配置错误（缺密钥/配置无效），null 表示模型正常。
  /// 内核照常启动（模型不拦内核），聊天栏据此提示「当前模型不可用」。
  String? get modelConfigError => null;

  /// 本轮异常是否意味着内核连接本身已断开。默认按「断开了」保守处理；
  /// 真正持有连接的传输层会返回连接的实时状态。
  bool get isConnected => false;

  /// 每一步模型调用的记账。内核不报（离线、适配器不支持）时就是空流，
  /// 界面因此显示「—」而不是 0——把「没测到」画成 0 是在编数据。
  Stream<StepUsage> get usage => const Stream.empty();
}

/// 内核主动投递的消息从连接接收，即使当前没有用户发起的轮次。
abstract interface class ProactiveTransport {
  Stream<ChatHistoryRecord> get proactiveMessages;
  void setChatBusy(bool busy);
}

/// 支持跨连接恢复会话的传输层。
abstract interface class ResumableDshTransport {
  String? get sessionId;
}

/// 支持真实内核预热的传输层。
///
/// 预热不能用裸 OpenAI 请求：系统提示词、工具集和输出上限只要不同，MLX
/// 仍会在用户首句重新编译。实现必须使用独立会话，不写当前对话的消息、
/// sessionId 或 token 用量。
abstract interface class WarmableDshTransport {
  Future<void> warmupModel();
}

/// 一次模型调用的 token 记账，字段与上游 `TokenUsage` 同名同义。
///
/// 三个输入桶**互斥**：`inputTokens` 只含未命中的部分，命中的在
/// `cacheReadTokens`、写入在 `cacheWriteTokens`（上游文档明确要求适配器把
/// provider 的 `prompt_tokens` 里的命中量减出去）。所以命中率是
/// `cacheRead / (input + cacheRead + cacheWrite)`，不能拿 input 当分母。
class TokenUsage {
  const TokenUsage({
    required this.inputTokens,
    required this.outputTokens,
    this.cacheReadTokens = 0,
    this.cacheWriteTokens = 0,
    this.reasoningTokens = 0,
    this.totalTokens,
  });

  final int inputTokens;
  final int outputTokens;
  final int cacheReadTokens;
  final int cacheWriteTokens;
  final int reasoningTokens;

  /// 上游给的总量；缺省时由三个输入桶加输出自己算出来。
  final int? totalTokens;

  int get promptTokens => inputTokens + cacheReadTokens + cacheWriteTokens;

  int get billedTokens => totalTokens ?? (promptTokens + outputTokens);
}

/// 一步的记账 + 这一步花了多久（TPS 的分母）。
class StepUsage {
  const StepUsage({required this.tokens, required this.elapsed});

  final TokenUsage tokens;
  final Duration elapsed;
}

/// 会话累计用量。界面只读这一个不可变对象。
class ChatUsage {
  const ChatUsage({
    this.tps = 0,
    this.totalTokens = 0,
    this.cacheHit = -1,
    this.contextTokens = 0,
  });

  /// 输出速度（token/s）。0 表示还没有一轮完整数据。
  final double tps;

  /// 本次会话累计计费 token。
  final int totalTokens;

  /// 缓存命中率 0..1；-1 表示内核没报缓存字段。
  final double cacheHit;

  /// 最近一次请求的输入规模（含缓存读写），用来算上下文占比。
  final int contextTokens;

  bool get hasSpeed => tps > 0;

  bool get hasCache => cacheHit >= 0;
}

/// 未接内核时的占位实现：如实说明原因，不假装能对话。
class UnavailableTransport implements DshTransport {
  @override
  String? get modelConfigError => null;

  const UnavailableTransport();

  @override
  void dispose() {}

  static const reason = '对话内核未连接：本机 dsh 运行时未启动';

  @override
  Future<void> connect() async {
    throw StateError(reason);
  }

  @override
  Stream<String> send(
    String text, {
    List<ChatAttachment> attachments = const [],
  }) async* {
    throw StateError(reason);
  }

  @override
  void resetSession() {}

  @override
  void stop() {}

  @override
  Future<void> close() async => dispose();

  @override
  Stream<StepUsage> get usage => const Stream.empty();

  @override
  bool get isConnected => false;
}

/// Only the foreground selection is global. All mutable turn state remains
/// inside the originating client, including pending sends and speech.
final foregroundChat = _foreground();
ChatClient get chatClient => foregroundChat.value;

/// 桌面切换客户端，手机在同一客户端上换历史。切回原角色或恢复备份时，
/// 旧的异步读取也不能继续交给新页面。
final _foregroundHistory = ValueNotifier<Object>(Object());
ValueListenable<Object> get foregroundHistory => _foregroundHistory;

ValueNotifier<ChatClient> _foreground() {
  final selection = ValueNotifier(ChatClient(speakReplies: settingsClient.boolean('voice.tts')));
  var previous = selection.value;
  selection.addListener(() {
    previous.inspection.arm(false);
    previous = selection.value;
    previous.inspection.note('切到前台');
    _foregroundHistory.value = Object();
  });
  settingsClient.addListener(() {
    selection.value.speakReplies = settingsClient.boolean('voice.tts');
  });
  return selection;
}
