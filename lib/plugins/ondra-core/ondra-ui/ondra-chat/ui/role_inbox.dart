import 'package:flutter/foundation.dart';

/// No conversation text is stored in this shared list.
typedef RoleStatus = ({
  int unread,
  bool online,
  bool busy,
  bool muted,
  bool starting,
  String? error,
});

const sleepingRole = (
  unread: 0,
  online: false,
  busy: false,
  muted: false,
  starting: false,
  error: null,
);

class RoleInbox extends ChangeNotifier {
  final _items = <String, RoleStatus>{};
  RoleStatus operator [](String id) => _items[id] ?? sleepingRole;
  int get total => _items.values.fold(0, (n, item) => n + item.unread);
  bool get busy => _items.values.any((e) => e.busy || e.starting);
  Future<void> Function(String id, bool paused)? pauseBackground;

  void put(String id, RoleStatus status) {
    if (_items[id] == status) return;
    _items[id] = status;
    notifyListeners();
  }

  void remove(String id) {
    if (_items.remove(id) != null) notifyListeners();
  }

  void reset() {
    _items.clear();
    notifyListeners();
  }
}

final roleInbox = RoleInbox();

abstract interface class DesktopSessions {
  Future<void> prepare({required bool reload});
  Future<void> pause();
  Future<void> closeTransports();
  void beginScheduling();
}
