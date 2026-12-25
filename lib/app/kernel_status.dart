import 'dart:async';

import 'package:flutter/foundation.dart';

/// 只记录各类数据的版本。不可见的页面无需读库，回来时仍能知道哪些数据变了。
final kernelStatus = KernelStatus();

class KernelStatus extends ChangeNotifier {
  bool _available = false;
  int _memory = 0;
  int _emotion = 0;
  int _relationship = 0;
  Timer? _batch;

  bool get available => _available;
  int get memory => _memory;
  int get emotion => _emotion;
  int get relationship => _relationship;

  /// 重新接入时不能假设停机、导入或恢复期间的数据仍和上次一致。
  void setAvailable(bool available) {
    if (_available == available) return;
    _batch?.cancel();
    _batch = null;
    _available = available;
    _memory++;
    _emotion++;
    _relationship++;
    notifyListeners();
  }

  void receive(Object? changed) {
    if (!_available || changed is! List) return;
    final memory = changed.contains('memory');
    final emotion = changed.contains('emotion');
    final relationship = changed.contains('relationship');
    if (!memory && !emotion && !relationship) return;
    if (memory) _memory++;
    if (emotion) _emotion++;
    if (relationship) _relationship++;
    // 多个插件独立提交的同一批写入只唤醒一次界面。空闲时没有时钟。
    if (!hasListeners) return;
    _batch ??= Timer(const Duration(milliseconds: 100), () {
      _batch = null;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _batch?.cancel();
    super.dispose();
  }
}
