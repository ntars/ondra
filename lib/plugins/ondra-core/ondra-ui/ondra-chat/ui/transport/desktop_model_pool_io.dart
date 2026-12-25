import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// Each authenticated channel belongs to one child for its entire lifetime.
/// Only request ids and local model metadata travel on it. Prompts, credentials
/// for the model and memory projection stay in the originating kernel.
class DesktopModelPool {
  DesktopModelPool._(this._server, this.capacity) {
    _server.listen(_accept);
  }

  static Future<DesktopModelPool> start({int capacity = 2}) async {
    if (capacity < 1) throw ArgumentError.value(capacity);
    return DesktopModelPool._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      capacity,
    );
  }

  final ServerSocket _server;
  final int capacity;
  final _random = Random.secure();
  final _keys = <String, String>{};
  final _sockets = <Socket, String?>{};
  final _waiting = <_Ticket>[];
  final _running = <_Ticket>{};
  final _last = <String, DateTime>{};
  Socket? _localOwner;
  _Ticket? _inspecting;
  Timer? _timeout;
  String? foreground;
  bool _closed = false;

  bool hasRequests(String role) =>
      _waiting.any((t) => t.role == role) ||
      _running.any((t) => t.role == role);

  bool inUse(String role) =>
      hasRequests(role) ||
      (_localOwner != null && _keys[_sockets[_localOwner]] == role);

  // An explicit update may restart an idle local host. Never take it away
  // from a different role that is currently generating through that host.
  bool canRestart(String role) =>
      !hasRequests(role) &&
      (_keys[_sockets[_localOwner]] != role || !_running.any((t) => t.local));

  DateTime? lastActivity(String role) => _last[role];

  Map<String, String> register(String role) {
    if (_closed) throw StateError('模型调度器已关闭。');
    final key = base64UrlEncode(List.generate(32, (_) => _random.nextInt(256)));
    _keys[key] = role;
    return {
      'ONDRA_MODEL_POOL_PORT': '${_server.port}',
      'ONDRA_MODEL_POOL_KEY': key,
    };
  }

  void revoke(String key) {
    _keys.remove(key);
    for (final socket in _sockets.keys.toList()) {
      if (_sockets[socket] == key) _drop(socket);
    }
  }

  void _accept(Socket socket) {
    if (_closed) {
      socket.destroy();
      return;
    }
    _sockets[socket] = null;
    socket.setOption(SocketOption.tcpNoDelay, true);
    final timer = Timer(const Duration(seconds: 5), () {
      if (_sockets[socket] == null) _drop(socket);
    });
    final buffer = <int>[];
    socket.listen(
      (bytes) {
        try {
          for (final byte in bytes) {
            if (buffer.length > 4096) throw const FormatException();
            if (byte != 10) {
              buffer.add(byte);
              continue;
            }
            final value = jsonDecode(utf8.decode(buffer)) as Map;
            buffer.clear();
            if (_sockets[socket] == null) {
              final key = value['key'];
              if (key is! String ||
                  !_keys.containsKey(key) ||
                  _sockets.containsValue(key)) {
                throw const FormatException();
              }
              _sockets[socket] = key;
              timer.cancel();
            } else {
              _receive(socket, value);
            }
          }
        } on Object {
          _drop(socket);
        }
      },
      onDone: () {
        timer.cancel();
        _drop(socket);
      },
      onError: (Object _) {
        timer.cancel();
        _drop(socket);
      },
      cancelOnError: true,
    );
    unawaited(
      socket.done.catchError((Object _) {
        _drop(socket);
      }),
    );
  }

  void _receive(Socket socket, Map data) {
    final role = _keys[_sockets[socket]]!;
    _last[role] = DateTime.now();
    final id = data['id'] as int;
    bool same(_Ticket t) => t.socket == socket && t.id == id;
    switch (data['op']) {
      case 'request':
        if (_waiting.any(same) || _running.any(same)) {
          throw const FormatException();
        }
        _waiting.add(
          _Ticket(
            socket,
            role,
            id,
            data['local'] == true,
            data['chat'] == true,
          ),
        );
      case 'release':
        _waiting.removeWhere(same);
        _running.removeWhere(same);
        if (_inspecting != null && same(_inspecting!)) _clearInspection();
      case 'status':
        final ticket = _inspecting;
        if (_localOwner != socket || ticket == null || ticket.serial != id) {
          return;
        }
        _clearInspection();
        final port = data['port'];
        final model = data['model'];
        final context = data['context'];
        if (port is int &&
            port > 0 &&
            port <= 65535 &&
            model is String &&
            model.isNotEmpty &&
            context is int) {
          _send(ticket.socket, {
            'id': ticket.id,
            'op': 'grant',
            'shared': {'port': port, 'model': model, 'context': context},
          });
        } else {
          // A failed launch leaves no model to share. Let this caller start it.
          _localOwner = ticket.socket;
          _send(ticket.socket, {'id': ticket.id, 'op': 'grant'});
        }
      default:
        throw const FormatException();
    }
    _drain();
  }

  void _send(Socket socket, Map<String, Object> value) {
    if (_sockets.containsKey(socket)) socket.writeln(jsonEncode(value));
  }

  void _drain() {
    while (!_closed && _running.length < capacity) {
      final localBusy = _running.any((t) => t.local);
      final eligible = _waiting.where((t) => !t.local || !localBusy);
      if (eligible.isEmpty) return;
      final oldest = eligible.first;
      // Do not indefinitely starve a background extraction.
      final ticket = DateTime.now().difference(oldest.queuedAt).inSeconds >= 15
          ? oldest
          : eligible.firstWhere(
              (t) => t.role == foreground && t.chat,
              orElse: () => oldest,
            );
      _waiting.remove(ticket);
      _running.add(ticket);
      final host = _localOwner;
      if (ticket.local && host != null && host != ticket.socket) {
        _inspecting = ticket;
        _send(host, {'op': 'inspect', 'id': ticket.serial});
        _timeout = Timer(const Duration(seconds: 5), () {
          _clearInspection();
          _send(ticket.socket, {'op': 'unavailable', 'id': ticket.id});
          _running.remove(ticket);
          _drain();
        });
      } else {
        if (ticket.local) _localOwner = ticket.socket;
        _send(ticket.socket, {'op': 'grant', 'id': ticket.id});
      }
    }
  }

  void _clearInspection() {
    _timeout?.cancel();
    _inspecting = null;
  }

  void _drop(Socket socket) {
    if (!_sockets.containsKey(socket)) return;
    _sockets.remove(socket);
    socket.destroy();
    _waiting.removeWhere((t) => t.socket == socket);
    _running.removeWhere((t) => t.socket == socket);
    if (_inspecting?.socket == socket) _clearInspection();
    if (_localOwner == socket) {
      _localOwner = null;
      final ticket = _inspecting;
      if (ticket != null) {
        _clearInspection();
        _running.remove(ticket);
        _waiting.insert(0, ticket);
      }
    }
    _drain();
  }

  Future<void> close() async {
    _closed = true;
    _clearInspection();
    _keys.clear();
    for (final socket in _sockets.keys.toList()) {
      _drop(socket);
    }
    await _server.close();
  }
}

class _Ticket {
  _Ticket(this.socket, this.role, this.id, this.local, this.chat);
  static int _next = 0;
  final int serial = ++_next;
  final DateTime queuedAt = DateTime.now();
  final Socket socket;
  final String role;
  final int id;
  final bool local;
  final bool chat;
}
