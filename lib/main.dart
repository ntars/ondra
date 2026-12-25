import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart' hide Text;

import 'design/text_i18n.dart';
import 'design/form_factor.dart';

import 'app/crash_log.dart';
import 'app/background_startup.dart';
import 'app/data_maintenance.dart';
import 'app/bundled_runtime.dart';
import 'app/home_dir.dart';
import 'app/independent_chat.dart';
import 'app/kernel_status.dart';
import 'app/model_warmup.dart';
import 'app/ondra_app.dart';
import 'app/runtime_seed.dart';
import 'app/window_geometry.dart';
import 'plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/persona_client.dart';
import 'plugins/ondra-core/ondra-ui/ondra-chat/ui/android_persona_switch.dart';
import 'plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'plugins/ondra-core/ondra-ui/ondra-chat/ui/desktop_sessions.dart';
import 'plugins/ondra-core/ondra-ui/ondra-chat/ui/transport/stdio_transport.dart';
import 'plugins/ondra-core/ondra-ui/ondra-plugins/ui/plugins_client.dart';
import 'plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_archive.dart';
import 'plugins/ondra-core/ondra-ui/ondra-backup/ui/backup_engine.dart';
import 'plugins/ondra-core/ondra-ui/ondra-settings/ui/settings_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    IndependentChat.claim();
  } on Object catch (error) {
    final message = error is StateError ? error.message : '无法访问独立聊天目录。';
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(message),
            ),
          ),
        ),
      ),
    );
    return;
  }

  // 全局错误捕获。没有这两个钩子，「崩溃上报」这个开关无论怎么设都不会
  // 有任何东西被上报——它连触发点都没有。
  //
  // 这里**不联网**：只写本地日志（`~/.ondra/logs/crash.log`）并弹一条通知。
  // 报给谁、报什么、走不走网，是「隐私与安全」里的开关决定的；
  // 而那个开关默认是关的。本地留一份堆栈是底线——用户来问「为什么闪退」时，
  // 没有这份东西就只能猜。
  // 构建期异常的可视化：release 下 Flutter 默认把异常 widget 画成一块
  // 灰板——用户看到的仍是「白屏/灰屏」，没有任何线索。换成一张可读的
  // 错误卡（本地日志照样写），崩溃至少会自己说话。
  ErrorWidget.builder = (details) {
    FlutterError.presentError(details);
    _logCrash('ErrorWidget', details.exception, details.stack);
    return ColoredBox(
      color: const Color(0xFFFFF3F3),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Text(
            '界面这一块没能画出来，已记录到本地日志。\n'
            '${details.exception}',
            style: const TextStyle(fontSize: 12, height: 1.4),
          ),
        ),
      ),
    );
  };
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    _logCrash('FlutterError', details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    _logCrash('PlatformDispatcher', error, stack);
    return true; // 已处理：不要让它在控制台再抛一次
  };

  // 只做「首帧必须已经知道」的事。开屏卡死的根因就在这一段：内核连接、
  // 插件扫描和首次解压曾经全部排在 `runApp()` 前面，而 Windows runner
  // 要等第一帧才显示窗口，用户因此只能看到一块不动的启动层。
  // 移动端持久数据目录要在任何数据落盘之前定好（prefs / 密钥 / 模型清单都
  // 以 ondraUserHome 为根）。桌面平台是空操作。
  await initMobileHome();
  // 桌面端在这里把窗口定成 960×600；web 上是空实现。
  await applyWindowGeometry();

  // 偏好在首帧之前读回来：字号与语言一旦晚一步，界面会先按默认值排一次版
  // 再重排，肉眼能看见一次抖。文件只有几百字节，同步读不会拖慢启动。
  settingsClient.load();

  String? boundPersonaId;
  final transport = StdioDshTransport(
    desktopProactive: true,
    boundPersonaId: ondraIsAndroid ? () => boundPersonaId : null,
    statusEvents: ondraIsAndroid ? kernelStatus : null,
    onDisconnected: ondraIsAndroid ? chatClient.onTransportDisconnected : null,
    onReady: (connected, connectionId) {
      unawaited(
        modelWarmup.start(
          ModelWarmupRequest(
            baseUrl: 'sdk://${connected.provider}/$connectionId',
            model: connected.modelId,
            run: (_) async {
              final timer = Stopwatch()..start();
              await connected.warmupModel();
              return ModelWarmupResult(timer.elapsed);
            },
          ),
        ),
      );
    },
  );

  final desktop = createDesktopSessions(transport);
  var reloadHistory = false;
  Future<void> restorePersonaChat() async {
    if (desktop != null) {
      try {
        await desktop.prepare(reload: reloadHistory);
      } on Object catch (error) {
        chatClient.markDisconnected('无法安全恢复角色，已停止加载。$error');
        rethrow;
      }
      reloadHistory = false;
      return;
    }
    // 任何一步失败时，包括冷启动分步容错和手动重连，都不能复用旧角色的会话。
    boundPersonaId = null;
    if (ondraIsAndroid && reloadHistory) {
      await personaClient.reloadAfterMaintenance();
    }
    final history = transport.preparePersona(
      personaClient.active.id,
      reload: reloadHistory,
    );
    await chatClient.usePersonaHistory(
      history,
      personaId: ondraIsMobile ? transport.chatPersonaId : null,
      sessions: ondraIsMobile ? transport.ownedSessions : null,
      reload: reloadHistory,
    );
    personaClient.bindChat(
      transport.chatPersonaId,
      identifyUnlisted: ondraIsAndroid,
    );
    boundPersonaId = personaClient.chatPersona.id;
    reloadHistory = false;
  }

  // 模型来源由 profile 里的 magpie 插件提供；Dart 侧不再持有模型配置，
  // 数据维护（备份恢复/清空/迁移）需要先停内核再动用户数据——把聊天
  // 客户端的停机协调接进 DataMaintenance。alpha.10 Windows 审查第 2 项：
  // 未注册时这些入口全部被「未接入内核停机协调」拦下。
  dataMaintenance
    ..pause = desktop?.pause ?? () async {
      if (ondraIsAndroid &&
          (mobileStartupPending.value || personaClient.selecting)) {
        throw StateError('正在准备或保存角色资料，请稍后重试。');
      }
      await chatClient.pauseKernel(graceful: ondraIsAndroid);
    }
    ..closeTransport = desktop?.closeTransports ?? chatClient.closeTransport
    ..resume = () async {
      final revision = personaClient.configurationRevision;
      final configuration = settingsClient.captureKernelConfiguration();
      await restorePersonaChat();
      // 读历史期间又改选了角色时，直接交回轮盘处理最新选择。
      if (ondraIsAndroid && androidPersonaSwitch.superseded) return;
      await chatClient.resumeKernel();
      desktop?.beginScheduling();
      if (chatClient.connected) {
        personaClient.markKernelApplied(revision);
        settingsClient.markKernelApplied(configuration);
      }
    }
    ..reload = () async {
      reloadHistory = true;
      await pluginsClient.load();
    };

  mobileStartupPending.value = ondraIsMobile;
  runApp(const OndraApp());

  // 首帧已经交出去了，下面这些才可以慢。`initAndroidRuntimeAssets` 在
  // 安卓首启要解压内核闭包、铺插件树，随后等待内核连接。
  final startup = BackgroundStartup(
    onError: (name, error, stack) => _logCrash('main/init:$name', error, stack),
    steps: [
      const StartupStep('initAndroidRuntimeAssets', initAndroidRuntimeAssets),
      StartupStep('personaClient.load', personaClient.load),
      // 插件清单读的是 `~/.ondra/dsh/profiles/ondra`，所以种子必须先铺。
      // 装在包里的是首次运行的种子：目录已存在就原样不动，用户自己更新过
      // 的插件不会被包里的旧快照盖掉（见 lib/app/runtime_seed.dart）。
      StartupStep('seedRuntimeProfile', () async => prepareRuntimeProfile()),
      StartupStep('pluginsClient.load', pluginsClient.load),
      // 离线也能先展示当前角色的历史：这一步只读磁盘上的 JSONL，不依赖内核。
      // 独立成步而不是塞进 runtime.start，是为了让「历史已还原」与「内核已连接」
      // 两件事在启动台账里分开；内核连不上时历史照样在屏上。
      StartupStep('chatClient.restoreHistory', restorePersonaChat),
      // 归属无法确定时不启动共享会话。
      StartupStep('runtime.start', () async {
        // P1 后模型来源由 profile 里的 magpie 插件决定，Dart 侧只负责接上传输层。
        // 与旧的启动绑定一样放在首帧之后，8 秒超时不挡界面。
        if (desktop == null) {
          chatClient.useTransport(transport);
          pluginsClient.readRuntime = transport.readPluginStatus;
          memoryArchiveRequest = transport.memoryArchive;
        } else {
          if (chatClient.desktopScope == null) return;
          desktop.beginScheduling();
        }
        final bootConfiguration = settingsClient.captureKernelConfiguration();
        final personaRevision = personaClient.configurationRevision;
        final connecting = chatClient.connect();
        if (ondraIsMobile) {
          mobileStartupPending.value = false;
          // 冷启动由传输层限时。提前结束等待会漏掉后续的配置确认。
          await connecting;
        } else {
          await connecting.timeout(
            const Duration(seconds: 8),
            onTimeout: () {},
          );
        }
        if (chatClient.connected) {
          settingsClient.markKernelApplied(bootConfiguration);
          personaClient.markKernelApplied(personaRevision);
          await pluginsClient.load();
        }
      }),
    ],
  );
  // 不 await：主壳已经可以绘制，内核稍后接通或如实显示失败原因。
  unawaited(
    startup.startAfterFirstFrame().whenComplete(() {
      mobileStartupPending.value = false;
    }),
  );

  // 自动备份在首帧之后才开始：开机第一秒不该和首帧抢磁盘。
  // 它只在应用活着的时候工作——空谷不常驻后台，见 `BackupScheduler` 的注释。
  backupScheduler.start();
}

/// 记一次崩溃。
///
/// 只写本地（`~/.ondra/crash/`），没有「往外发」的开关——接收端还不存在，
/// 留一个永远发不出去的开关等于让用户以为有人在看。用户来问「为什么闪退」
/// 时，把这份堆栈发出来就够了。
void _logCrash(String scope, Object error, StackTrace? stack) {
  CrashLog.write(scope, error, stack);
}
