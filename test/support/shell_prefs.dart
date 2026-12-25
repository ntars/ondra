import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/app/prefs.dart';

/// 以完成过首次引导的用户进入主界面，避免向导在布局检查时异步加载人设。
void useReturningUserPrefs() {
  final home = Directory.systemTemp.createTempSync('ondra-shell-');
  setPrefHome(home.path);
  addTearDown(() {
    setPrefHome(null);
    home.deleteSync(recursive: true);
  });
  writePref('onboardingDone', '1');
}
