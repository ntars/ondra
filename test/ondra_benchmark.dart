/// 可复现基准：Dart 侧启动路径 + 关键界面切页帧耗时（flutter test headless 口径）。
///
/// 文件名不以 `_test.dart` 结尾，普通 `flutter test` 不会自动执行它；由
/// `node tool/benchmark.mjs` 显式调用：
///   flutter test test/ondra_benchmark.dart --reporter compact
///
/// 测量边界（报告里必须同样写清）：
/// - 测的是 Flutter 测试引擎（flutter_tester）里真实 `OndraApp` 的构建/布局/
///   首帧调度耗时，不是桌面进程启动、Flutter engine 初始化、GPU 光栅化或
///   vsync 后的实际屏幕帧率；
/// - 启动屏的 700ms 品牌停留是 fake clock 定时器，只作为配置值单列，不冒充
///   真实墙钟等待；
/// - 内核连接、插件加载、首次备份等首帧后后台步骤不在此基准内（需真机/装配
///   runtime 验证）。
///
/// 结果写到 `ONDRA_BENCH_OUT` 指定的 JSON 文件（由 tool/benchmark.mjs 传入）；
/// 未设置时也打印一行 `ONDRA_BENCH_JSON:` 方便手工运行解析。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/app/keychain.dart';
import 'package:ondra/app/ondra_app.dart';
import 'package:ondra/app/platform_actions.dart';
import 'package:ondra/app/prefs.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/contracts/backup_model.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-backup/ui/backup_actions.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-logs/ui/log_page.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-logs/ui/log_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_page.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/settings_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_body.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-transfer/ui/transfer_actions.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-transfer/ui/transfer_model.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/boot_screen.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/chassis.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/registry.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ui/shell_state.dart';

import 'support/form_factor.dart';

const int _defaultIterations = 5;
const int _frameCycles = 3;
const int _configuredBootHoldMs = 700;

int _envInt(String name, int fallback) {
  final raw = Platform.environment[name];
  final value = raw == null ? null : int.tryParse(raw);
  if (value == null || value <= 0) return fallback;
  return value;
}

Map<String, num> _stats(List<double> values) {
  if (values.isEmpty) {
    return const {
      'count': 0,
      'min_ms': 0,
      'median_ms': 0,
      'p95_ms': 0,
      'max_ms': 0,
      'mean_ms': 0,
    };
  }
  final sorted = [...values]..sort();
  double percentile(double p) {
    final index = ((sorted.length - 1) * p).round();
    return sorted[index];
  }

  final sum = sorted.fold<double>(0, (a, b) => a + b);
  return {
    'count': sorted.length,
    'min_ms': double.parse(sorted.first.toStringAsFixed(3)),
    'median_ms': double.parse(percentile(0.5).toStringAsFixed(3)),
    'p95_ms': double.parse(percentile(0.95).toStringAsFixed(3)),
    'max_ms': double.parse(sorted.last.toStringAsFixed(3)),
    'mean_ms': double.parse((sum / sorted.length).toStringAsFixed(3)),
  };
}

double _ms(int micros) => micros / 1000.0;

void _installStubs() {
  memorySnapshotLoader = () async =>
      const MemorySnapshot(facts: [], links: [], note: 'benchmark');
  memoryRevisions = () => const Stream<StatusRevision>.empty();
  logEntriesLoader = (LogKind kind, {int maxLines = 200}) async =>
      const <LogEntry>[];
  PlatformActions.probe = const PlatformActionsProbe();
  backupOverviewLoader = () async =>
      BackupOverview.empty.copyWithNote('benchmark');
  statusSnapshotLoader = ({revision, previous}) async => StatusSnapshot.empty;
  transferLoader = () async => TransferSnapshot.empty;
  Keychain.existsProbe = (_) async => false;
}

Future<void> _disposeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Dart 侧启动路径与关键页面切帧基准',
    (tester) async {
      final prefsHome = Directory.systemTemp.createTempSync('ondra-bench-');
      setPrefHome(prefsHome.path);
      addTearDown(() {
        setPrefHome(null);
        if (prefsHome.existsSync()) prefsHome.deleteSync(recursive: true);
      });
      writePref('onboardingDone', '1');
      _installStubs();

      tester.view.physicalSize = const Size(960, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      // 首帧前同步读取偏好（与 lib/main.dart 同一个入口，只读隔离临时目录）。
      final prefsWatch = Stopwatch()..start();
      settingsClient.load();
      prefsWatch.stop();
      final prefsLoadMs = _ms(prefsWatch.elapsedMicroseconds);

      final iterations = _envInt('ONDRA_BENCH_ITERATIONS', _defaultIterations);

      // 预热一次：加载字体/资源缓存与首次编译树，不计入样本。
      await tester.pumpWidget(const OndraApp());
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump(const Duration(milliseconds: 300));
      await _disposeApp(tester);

      final bootFrames = <double>[];
      final shellFrames = <double>[];
      for (var i = 0; i < iterations; i++) {
        await _disposeApp(tester);

        final bootWatch = Stopwatch()..start();
        await tester.pumpWidget(const OndraApp());
        bootWatch.stop();
        bootFrames.add(_ms(bootWatch.elapsedMicroseconds));
        expect(find.byType(BootScreen), findsOneWidget);

        final shellWatch = Stopwatch()..start();
        await tester.pump(const Duration(milliseconds: 900));
        shellWatch.stop();
        shellFrames.add(_ms(shellWatch.elapsedMicroseconds));
        expect(find.byType(OndraChassis), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 300));
      }

      // 关键页面切帧：让主壳稳定后依次切换全部模块，每页量一次首帧构建/布局。
      await _disposeApp(tester);
      await tester.pumpWidget(const OndraApp());
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(OndraChassis), findsOneWidget);
      final shell =
          ShellScope.of(tester.element(find.byType(OndraChassis)));
      final modules = OndraRegistry.all.map((m) => m.id).toList();
      final switchFrames = <double>[];
      final perModule = <String, List<double>>{};
      for (var cycle = 0; cycle < _frameCycles; cycle++) {
        for (final id in modules) {
          shell.activeId = id;
          final switchWatch = Stopwatch()..start();
          await tester.pump();
          switchWatch.stop();
          final elapsed = _ms(switchWatch.elapsedMicroseconds);
          switchFrames.add(elapsed);
          perModule.putIfAbsent(id, () => []).add(elapsed);
          // 让页面入场/切换动画走完，再切下一页；这段稳定时间不计入帧耗时。
          await tester.pump(const Duration(milliseconds: 320));
        }
      }

      // 只校验基准可重复跑通且页面确实切换过（不在测试里写死性能阈值，
      // 避免把机器抖动变成 CI 随机失败源）。
      expect(switchFrames, isNotEmpty);
      expect(shell.activeId, modules.last);
      expect(tester.takeException(), isNull);

      await _disposeApp(tester);

      final frameStats = _stats(switchFrames);
      final medianFrame = (frameStats['median_ms'] as num).toDouble();
      final result = <String, Object?>{
        'schema': 1,
        'measured_at': DateTime.now().toUtc().toIso8601String(),
        'dart_version': Platform.version.split(' ').first,
        'metrics': {
          'startup': {
            'iterations': iterations,
            'prefs_load_cold_ms': double.parse(prefsLoadMs.toStringAsFixed(3)),
            'boot_screen_first_frame_ms': _stats(bootFrames),
            'main_shell_first_frame_ms': _stats(shellFrames),
            'configured_boot_hold_ms': _configuredBootHoldMs,
          },
          'frame': {
            'modules': modules,
            'cycles': _frameCycles,
            'page_switch_frame_ms': frameStats,
            'derived_fps_from_median_frame_ms': medianFrame > 0
                ? double.parse((1000 / medianFrame).toStringAsFixed(1))
                : 0,
            'per_module_median_ms': {
              for (final entry in perModule.entries)
                entry.key: _stats(entry.value)['median_ms'],
            },
            'samples_ms': [
              for (final sample in switchFrames)
                double.parse(sample.toStringAsFixed(3)),
            ],
          },
        },
        'boundary': {
          'engine': 'flutter test / flutter_tester (headless, fake async)',
          'includes': [
            'settingsClient.load sync prefs read from isolated temp HOME',
            'OndraApp widget build/layout and frame scheduling for BootScreen and main shell',
            'all 10 registry modules page-switch first-frame build/layout',
          ],
          'excludes': [
            'native process launch, Flutter engine initialization, GPU rasterization and compositor vsync',
            'real wall-clock 700 ms boot-screen hold',
            'background startup steps after first frame (persona/plugin loads, kernel connect, backup scheduler)',
          ],
          'note':
              'page_switch_frame_ms measures headless debug-test frame build/layout, not real display FPS; derived_fps is 1000/median of that same debug headless metric and must not be compared to 60 Hz vsync. Verify real device FPS separately.',
        },
      };
      final encoded = const JsonEncoder.withIndent('  ').convert(result);
      final outPath = Platform.environment['ONDRA_BENCH_OUT'];
      if (outPath != null && outPath.trim().isNotEmpty) {
        File(outPath).writeAsStringSync('$encoded\n');
      }
      // ignore: avoid_print
      print('ONDRA_BENCH_JSON:$encoded');
    },
    variant: desktopFormFactor,
  );
}
