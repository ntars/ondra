import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart' show AppLifecycleListener;

import '../../../../../app/crash_log.dart';
import '../../../../../app/data_maintenance.dart';
import '../../../../../design/avatar.dart';
import '../../ondra-memory/ui/memory_archive.dart';
import '../../ondra-plugins/ui/plugins_client.dart';
import '../../ondra-settings/ondra-persona/ui/persona_client.dart';
import '../../ondra-settings/ui/notify.dart';
import '../../ondra-settings/ui/settings_client.dart';
import 'chat_client.dart';
import 'role_inbox.dart';
import 'transport/desktop_model_pool_io.dart';
import 'transport/desktop_roster_io.dart';
import 'transport/stdio_transport_io.dart';

DesktopSessions? createDesktopSessions(StdioDshTransport transport) {
  if (!transport.desktopProactive) return null;
  final desktop = DesktopChats(
    personaClient,
    (pool, id) => StdioDshTransport(
      desktopProactive: true,
      modelPool: pool,
      onReady: (connected, serial) {
        // A scheduled wake must not also pay for a foreground model warmup.
        if (pool.foreground == id) transport.onReady?.call(connected, serial);
      },
    ),
    previousPersona: transport.previousDesktopPersona,
  );
  desktop._lifecycle = AppLifecycleListener(
    onExitRequested: desktop._onExitRequested,
  );
  return desktop;
}

class _Chat {
  _Chat(this.id, this.client, this.transport, this.touched);
  final String id;
  final ChatClient client;
  final StdioDshTransport transport;
  DateTime touched;
  DateTime? reconnectAt;
  int retries = 0;
  bool woken = false;
  bool starting = false;
  String? failure;
}

/// One desktop coordinator owns foreground selection, process admission and
/// maintenance. Ordinary sends and replies never wait for the control queue.
class DesktopChats implements DesktopSessions {
  DesktopChats(
    this.personas,
    this.create, {
    this.capacity = 3,
    this.previousPersona,
    this.now = DateTime.now,
    RoleInbox? inbox,
  }) : assert(capacity >= 2),
       inbox = inbox ?? roleInbox;

  final PersonaClient personas;
  final StdioDshTransport Function(DesktopModelPool, String) create;
  final RoleInbox inbox;
  final int capacity;
  final DateTime Function() now;
  final String? Function()? previousPersona;
  final _chats = <String, _Chat>{};
  DesktopModelPool? _pool;
  DesktopRoster? _roster;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  Future<void>? _closing;
  bool _paused = false;
  bool _checking = false;
  String? _current;
  Future<void> _tail = Future.value();
  Future<void> _control(Future<void> Function() task) {
    final next = _tail.then((_) => task());
    _tail = next.catchError((Object _) {});
    return next;
  }

  bool _busy(_Chat chat) =>
      chat.client.busy ||
      chat.transport.working ||
      (_pool?.inUse(chat.id) ?? false);

  void _report(String id) {
    final chat = _chats[id];
    inbox.put(id, (
      unread: _roster?.unread[id] ?? 0,
      online: chat?.transport.isConnected ?? false,
      busy:
          chat != null &&
          !chat.starting &&
          (chat.client.busy || chat.transport.replying),
      starting: chat?.starting ?? false,
      muted: _roster?.muted.contains(id) ?? false,
      error: chat?.failure,
    ));
  }

  void _save() {
    try {
      _roster?.save();
    } on Object catch (error, stack) {
      CrashLog.write('desktop-inbox', error, stack);
    }
  }

  void _delivered(_Chat chat, String text, bool proactive) {
    if (_chats[chat.id] != chat) return;
    chat.touched = now();
    if (chat.id != _current) {
      final roster = _roster!;
      roster.unread.update(chat.id, (v) => v + 1, ifAbsent: () => 1);
      _save();
      _report(chat.id);
      final name = personas.packs
          .where((p) => p.id == chat.id)
          .firstOrNull
          ?.displayName;
      unawaited(OndraNotify.tell(name ?? '空谷', '有一条新消息'));
    } else if (!proactive) {
      unawaited(OndraNotify.tell('空谷回你了', text));
    }
  }

  _Chat _get(String id) => _chats.putIfAbsent(id, () {
    if (!personas.packs.any((p) => p.id == id)) throw StateError('角色未安装。');
    final transport = create(_pool!, id);
    final history = transport.bindRole(id, initialId: personas.active.id);
    final role = transport.role!;
    final client = ChatClient(
      transport: transport,
      history: history,
      desktopScope: (
        id: role.id,
        database: role.database,
        emotionDatabase: role.original
            ? role.database
            : '${role.root}/user/emotion.db',
        original: role.original,
        sessions: transport.ownedSessions,
      ),
    );
    final chat = _Chat(id, client, transport, now());
    client.onDelivery = (text, proactive) => _delivered(chat, text, proactive);
    client.onSendFailure = (reason) {
      if (_closing != null || _chats[id] != chat) return;
      if (_current == id) {
        unawaited(OndraNotify.tell('这一轮没走通', reason));
        return;
      }
      chat.failure = '发送失败，草稿已保留';
      final name = personas.packs
          .where((p) => p.id == id)
          .firstOrNull
          ?.displayName;
      unawaited(OndraNotify.tell(name ?? '空谷', '消息未送达，已保留草稿'));
    };
    transport.onActivity = () {
      if (_chats[id] == chat) _report(id);
    };
    transport.onUnexpectedClose = () {
      if (_paused || _chats[id] != chat) return;
      chat.reconnectAt = now().add(const Duration(seconds: 10));
      chat.failure = '连接中断，等待重连';
      client.markDisconnected('角色连接中断，正在等待重连。');
    };
    client.addListener(() {
      if (_chats[id] != chat) return;
      if (client.busy) chat.touched = now();
      if (client.connected &&
          transport.isConnected &&
          chat.reconnectAt != null) {
        chat.reconnectAt = null;
        chat.retries = 0;
        chat.failure = null;
      }
      _report(id);
    });
    return chat;
  });

  void _select(_Chat next) {
    final old = _chats[_current];
    final roster = _roster!;
    if (old != next) {
      old?.client.speakReplies = false;
      old?.touched = now();
      if (old != null && roster.muted.contains(old.id)) {
        _activity(old, false);
      }
    }
    _current = next.id;
    _pool!.foreground = next.id;
    next.client.speakReplies = settingsClient.boolean('voice.tts');
    next.touched = now();
    next.woken = false;
    next.failure = null;
    _activity(next, true);
    roster.visited.add(next.id);
    roster.unread.remove(next.id);
    pluginsClient.readRuntime = next.transport.readPluginStatus;
    memoryArchiveRequest = next.transport.memoryArchive;
    avatarStore.bindDesktop(next.transport.avatarDirectory);
    foregroundChat.value = next.client;
    _report(next.id);
    _save();
  }

  void _activity(_Chat chat, bool enabled, {bool wake = false}) {
    try {
      chat.transport.allowProactive(enabled, wake: wake);
    } on Object catch (error, stack) {
      chat.failure = '后台状态同步失败';
      CrashLog.write('desktop-activity', error, stack);
      _report(chat.id);
      if (!enabled) unawaited(chat.client.closeTransport());
    }
  }

  @override
  Future<void> prepare({required bool reload}) => _control(() async {
    if (_closing != null) return;
    _pool ??= await DesktopModelPool.start();
    if (reload) {
      final retired = _chats.values.toList();
      _chats.clear();
      _current = null;
      avatarStore.bindDesktop(null);
      foregroundChat.value = ChatClient();
      for (final chat in retired) {
        chat.client.dispose();
      }
      _roster = null;
      inbox.reset();
      await personas.reloadAfterMaintenance();
    }
    final chat = _get(personas.desktopStartId(previousPersona?.call()));
    if (_roster == null) {
      final roster = DesktopRoster(
        chat.transport.roleDirectory.parent,
        chat.transport.role!.database,
      );
      // Preserve muted/unread records for packs held back after a restore.
      roster.load(personas.installed.map((p) => p.id));
      _roster = roster;
      for (final pack in personas.packs) {
        if (roster.visited.contains(pack.id)) _report(pack.id);
      }
    }
    await chat.client.restoreHistory();
    _select(chat);
    personas.activateChat = _activate;
    personas.bindChat(chat.id);
    personas.publishPersona = _publishPersona;
    personas.retireChat = _retire;
    inbox.pauseBackground = _mute;
    _paused = _closing != null;
  });

  void _available() {
    if (_paused || dataMaintenance.locked) throw StateError('数据维护期间暂停切换。');
  }

  Future<void> _activate(String id, Future<void> Function() save) =>
      _control(() async {
        _available();
        final chat = _get(id);
        final wasOpen = chat.transport.isConnected;
        try {
          await _open(chat, background: false);
          _available();
          if (!chat.transport.isConnected) throw StateError('目标角色连接已断开。');
          await save();
          _roster!.hasSelected = true;
          _select(chat);
        } on Object {
          if (!wasOpen && chat.id != _current) await _sleep(chat);
          rethrow;
        }
      });

  Future<void> _open(
    _Chat chat, {
    required bool background,
    Set<String> due = const {},
  }) async {
    if (chat.transport.isConnected) return;
    final online = _chats.values.where(
      (other) =>
          other != chat &&
          (other.transport.isConnected || other.transport.working),
    );
    final wait = Stopwatch()..start();
    while (online.length >= capacity) {
      final at = now();
      final idle =
          online
              .where(
                (c) =>
                    c.id != _current &&
                    !_busy(c) &&
                    (!background ||
                        (!due.contains(c.id) &&
                            (due.contains(chat.id) ||
                                at.difference(c.touched) >=
                                    Duration(seconds: c.woken ? 20 : 75)))),
              )
              .toList()
            ..sort((a, b) => a.touched.compareTo(b.touched));
      if (idle.isEmpty) {
        if (background) return;
        if (wait.elapsed < const Duration(seconds: 8)) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          _available();
          continue;
        }
        throw StateError('其他角色正在处理消息，稍后可切换。');
      }
      await _sleep(idle.first);
    }
    _available();
    chat.starting = true;
    chat.failure = null;
    _report(chat.id);
    try {
      await chat.client.restoreHistory();
      await chat.client.connect();
      if (!chat.transport.isConnected) {
        throw StateError(chat.client.offlineReason ?? '连接失败');
      }
      chat.touched = now();
      chat.woken = background;
      if (background) _activity(chat, true, wake: true);
    } on Object {
      chat.failure = '连接失败';
      rethrow;
    } finally {
      chat.starting = false;
      _report(chat.id);
    }
  }

  Future<void> _sleep(_Chat chat) async {
    chat.reconnectAt = null;
    _activity(chat, false);
    await chat.client.closeTransport();
    _roster?.checked[chat.id] = now();
    _save();
    _report(chat.id);
  }

  void _requireIdle(_Chat chat) {
    if (chat.client.busy ||
        chat.transport.working ||
        !_pool!.canRestart(chat.id)) {
      throw StateError('角色仍在处理任务，请完成后重试。');
    }
  }

  Future<void> _publishPersona(String id, Future<void> Function() publish) =>
      _control(() async {
        _available();
        final chat = _chats[id];
        if (chat == null) return publish();
        _requireIdle(chat);
        if (!chat.transport.isConnected) return publish();
        chat.client.updatingPersona = true;
        try {
          await _sleep(chat);
          await publish();
          await _open(chat, background: false);
          _activity(chat, id == _current || !_roster!.muted.contains(id));
        } on Object {
          // The store rolls back both files after this callback fails. Retry
          // the original role on the next tick, without replaying any turns.
          chat.reconnectAt = now();
          chat.failure = '更新失败，等待重连';
          _report(id);
          rethrow;
        } finally {
          chat.client.updatingPersona = false;
        }
      });

  Future<void> _retire(String id) => _control(() async {
    _available();
    final chat = _chats[id];
    if (id == _current) throw StateError('请先切换到其他角色。');
    if (chat != null) {
      _requireIdle(chat);
      await _sleep(chat);
      _chats.remove(id);
      chat.client.dispose();
    }
    _roster?.visited.remove(id);
    _roster?.muted.remove(id);
    _roster?.unread.remove(id);
    inbox.remove(id);
    _save();
  });

  Future<void> _mute(String id, bool muted) => _control(() async {
    _available();
    if (!personas.packs.any((p) => p.id == id)) return;
    final roster = _roster!;
    final wasMuted = roster.muted.contains(id);
    if (muted) {
      roster.muted.add(id);
    } else {
      roster.muted.remove(id);
      roster.checked.remove(id);
    }
    try {
      roster.save();
    } on Object {
      if (wasMuted) {
        roster.muted.add(id);
      } else {
        roster.muted.remove(id);
      }
      rethrow;
    }
    final chat = _chats[id];
    if (chat != null && id != _current) {
      _activity(chat, !muted && chat.transport.isConnected);
      if (muted && !_busy(chat)) await _sleep(chat);
    }
    _report(id);
  });

  @override
  void beginScheduling() {
    if (_closing != null) return;
    _timer?.cancel();
    _timer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => unawaited(checkBackground()),
    );
  }

  Future<void> checkBackground() async {
    final roster = _roster;
    if (_checking ||
        _paused ||
        dataMaintenance.locked ||
        personas.selecting ||
        roster == null) {
      return;
    }
    _checking = true;
    try {
      final at = now();
      final enabled = personas.packs.map((p) => p.id).toSet();
      final background = roster.visited.any(
        (id) =>
            enabled.contains(id) &&
            id != _current &&
            !roster.muted.contains(id),
      );
      final due = background ? await roster.deadlines(at) : <String>{};
      await _control(() async {
        if (_paused ||
            dataMaintenance.locked ||
            personas.selecting ||
            _roster != roster) {
          return;
        }
        for (final chat in _chats.values.toList()) {
          _report(chat.id);
          final retry = chat.reconnectAt;
          if (retry != null &&
              !at.isBefore(retry) &&
              !_busy(chat) &&
              (chat.id == _current || !roster.muted.contains(chat.id))) {
            try {
              await _open(chat, background: chat.id != _current, due: due);
              if (!chat.transport.isConnected) continue;
              if (chat.id == _current) _activity(chat, true);
            } on Object {
              chat.retries++;
              chat.reconnectAt = at.add(
                Duration(seconds: 20 << chat.retries.clamp(0, 4)),
              );
            }
            return;
          }
          if (chat.id == _current ||
              !chat.transport.isConnected ||
              _busy(chat)) {
            continue;
          }
          final last = _pool!.lastActivity(chat.id);
          if (last != null && last.isAfter(chat.touched)) chat.touched = last;
          if (roster.muted.contains(chat.id) ||
              (!due.contains(chat.id) &&
                  at.difference(chat.touched) >= const Duration(minutes: 10))) {
            await _sleep(chat);
          }
        }
        final hot = {
          ?_current,
          for (final c in _chats.values)
            if (c.transport.isConnected || c.reconnectAt != null) c.id,
        };
        final id = roster.nextWake(at, hot, due, enabled: enabled);
        if (id == null) return;
        try {
          await _open(_get(id), background: true, due: due);
        } on Object {
          roster.checked[id] = at;
          _save();
          rethrow;
        }
      });
    } on Object catch (error, stack) {
      CrashLog.write('desktop-wake', error, stack);
    } finally {
      _checking = false;
    }
  }

  @override
  Future<void> pause() => _control(() async {
    if (personas.selecting ||
        _chats.values.any(
          (c) =>
              c.client.busy ||
              c.transport.working ||
              (_pool?.hasRequests(c.id) ?? false),
        )) {
      throw StateError('有角色正在切换、回复或整理记忆，完成后再进行数据维护。');
    }
    _paused = true;
    _timer?.cancel();
    for (final chat in _chats.values) {
      _activity(chat, false);
    }
  });

  @override
  Future<void> closeTransports() => _control(() async {
    await Future.wait(_chats.values.map((c) => c.client.closeTransport()));
    _save();
  });

  // Windows 关闭最后一个窗口后会直接结束 Dart 进程。趁宿主仍在等待
  // 退出响应，先让每个内核保存会话并清理本次启动的端点与目录。
  Future<AppExitResponse> _onExitRequested() async {
    try {
      await shutdown().timeout(const Duration(seconds: 8));
    } on Object catch (error, stack) {
      CrashLog.write('desktop-exit', error, stack);
    }
    return AppExitResponse.exit;
  }

  Future<void> shutdown() => _closing ??= _shutdown();

  Future<void> _shutdown() async {
    _paused = true;
    _timer?.cancel();
    for (final chat in _chats.values) {
      _activity(chat, false);
      if (chat.client.busy) chat.client.stop();
    }
    await closeTransports();
    for (final chat in _chats.values) {
      chat.client.dispose();
    }
    _chats.clear();
    avatarStore.bindDesktop(null);
    await _pool?.close();
    _pool = null;
    personas.activateChat = null;
    personas.publishPersona = null;
    personas.retireChat = null;
    inbox.pauseBackground = null;
    _lifecycle?.dispose();
    _lifecycle = null;
  }
}
