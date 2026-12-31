import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/design/primitives.dart';
import 'package:ondra/design/theme.dart';
import 'package:ondra/app/model_api_probe.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-onboarding/ui/onboarding_model.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-onboarding/ui/onboarding_wizard.dart';

const _baseDefaults = OnboardingDefaults(
  personaName: '哦鲸鲸',
  personaTagline: '住在硬盘里的鲸鱼女仆',
  relationId: 'skill',
  relationLabel: '遵循 Skill 原设定',
);

class _FakeActions implements OnboardingActions {
  _FakeActions([this.defaults = _baseDefaults]);

  final OnboardingDefaults defaults;
  int permissionLoads = 0;
  OnboardingBasics? basics;
  OnboardingDetails? details;
  String? selectedChannel;
  OnboardingConnection? connection;
  bool? permissionsAccepted;
  int completed = 0;
  final List<String> handledPermissions = [];

  @override
  Future<OnboardingDefaults> loadDefaults() async => defaults;

  @override
  Future<OnboardingActionResult> saveBasics(OnboardingBasics value) async {
    basics = value;
    return const OnboardingActionResult.ok();
  }

  @override
  Future<OnboardingActionResult> saveDetails(OnboardingDetails value) async {
    details = value;
    return const OnboardingActionResult.ok();
  }

  @override
  Future<OnboardingActionResult> selectChannel(String channelId) async {
    selectedChannel = channelId;
    return const OnboardingActionResult.ok();
  }

  @override
  Future<OnboardingActionResult> saveConnection(
    OnboardingConnection value,
  ) async {
    connection = value;
    return const OnboardingActionResult.ok('QQ 通道已保存');
  }

  @override
  Future<List<OnboardingPermissionInfo>> loadPermissions() async {
    permissionLoads += 1;
    return const [
      OnboardingPermissionInfo(
        id: 'files',
        name: '文件读写（用户数据目录）',
        detail: '用于保存对话、记忆和备份。',
        granted: true,
        requiredPermission: true,
      ),
      OnboardingPermissionInfo(
        id: 'kernel',
        name: '启动本机内核（子进程）',
        detail: '用于运行模型与插件。',
        granted: true,
        requiredPermission: true,
      ),
      OnboardingPermissionInfo(
        id: 'screen',
        name: '屏幕录制',
        detail: '用于读取当前屏幕内容。',
        granted: false,
        requiredPermission: false,
        actionLabel: '打开设置',
      ),
      OnboardingPermissionInfo(
        id: 'notifications',
        name: '通知',
        detail: '用于在后台任务完成时提醒。',
        granted: null,
        requiredPermission: false,
        actionLabel: '申请',
      ),
    ];
  }

  @override
  Future<OnboardingActionResult> handlePermission(
    String id, {
    String? actionLabel,
  }) async {
    handledPermissions.add(id);
    return const OnboardingActionResult.ok('已请求通知权限');
  }

  @override
  Future<OnboardingActionResult> complete({
    required bool permissionsAccepted,
  }) async {
    this.permissionsAccepted = permissionsAccepted;
    completed += 1;
    return const OnboardingActionResult.ok();
  }
}

Future<void> _setSize(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _host(
  _FakeActions actions, {
  required VoidCallback onDone,
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) {
  return MaterialApp(
    theme: ondraTheme(brightness),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(
      body: OnboardingWizard(actions: actions, onDone: onDone),
    ),
  );
}

void main() {
  testWidgets('五步走完：称呼、人设、通道、API 与权限依次写入', (tester) async {
    await _setSize(tester, const Size(1200, 900));
    final actions = _FakeActions();
    var done = false;
    await tester.pumpWidget(_host(actions, onDone: () => done = true));
    await tester.pumpAndSettle();

    // 第一步：基础设置。
    expect(find.text('认识彼此'), findsWidgets);
    expect(find.text('她怎么称呼你'), findsOneWidget);
    final basicsFields = find.byType(TextField);
    expect(basicsFields, findsNWidgets(2));
    await tester.enterText(basicsFields.at(0), '小满');
    await tester.enterText(basicsFields.at(1), '阿满');
    await tester.tap(find.text('恋人'));
    await tester.pump();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(actions.basics?.userAddress, '小满');
    expect(actions.basics?.nickname, '阿满');
    expect(actions.basics?.relationId, 'partner');

    // 第二步：人设浓度、回复长度、情绪与分条。
    expect(find.text('人格浓度'), findsOneWidget);
    expect(find.textContaining('50'), findsWidgets);
    await tester.tap(find.text('详细'));
    await tester.tap(find.text('明显时才表现'));
    await tester.tap(find.byType(OndraSwitch));
    await tester.pump();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(actions.details?.toneLevel, 50);
    expect(actions.details?.replyLength, '2');
    expect(actions.details?.emotionLevel, 'open');
    expect(actions.details?.splitMessages, isFalse);

    // 第三步：选择 QQ 通道。
    expect(find.text('本机应用'), findsOneWidget);
    await tester.tap(find.text('QQ'));
    await tester.pump();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(actions.selectedChannel, 'bot-qq');

    // 第四步：自定义 API；空表单会被拦住，填完后保存。
    expect(find.text('模型 API'), findsOneWidget);
    await tester.tap(find.text('自定义 API'));
    await tester.pump();
    await tester.tap(find.text('下一步'));
    await tester.pump();
    expect(find.textContaining('请填写完整的 HTTP 或 HTTPS API 基础地址'), findsOneWidget);
    expect(actions.connection, isNull);

    final connectionFields = find.byType(TextField);
    await tester.enterText(
      connectionFields.at(0),
      'https://api.example.com/v1',
    );
    await tester.enterText(connectionFields.at(1), 'ondra-test-model');
    await tester.enterText(connectionFields.at(2), 'sk-test');
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(actions.connection?.modelMode, 'custom');
    expect(actions.connection?.baseUrl, 'https://api.example.com/v1');
    expect(actions.connection?.modelId, 'ondra-test-model');
    expect(actions.connection?.apiKey, 'sk-test');
    expect(actions.connection?.channelId, 'bot-qq');

    // 第五步：权限列表与完成。
    expect(find.text('本机权限'), findsOneWidget);
    expect(find.text('文件读写（用户数据目录）'), findsOneWidget);
    expect(find.text('已授权'), findsNWidgets(2));
    expect(find.text('未授权'), findsOneWidget);
    expect(find.text('待确认'), findsOneWidget);
    await tester.tap(find.text('申请'));
    await tester.pumpAndSettle();
    expect(actions.handledPermissions, ['notifications']);

    await tester.tap(find.text('完成并开始使用'));
    await tester.pumpAndSettle();
    expect(actions.permissionsAccepted, isTrue);
    expect(actions.completed, 1);
    expect(done, isTrue);
  });

  testWidgets('跳过引导会记下未授权并提出，不丢进死路', (tester) async {
    await _setSize(tester, const Size(1200, 900));
    final actions = _FakeActions();
    var done = false;
    await tester.pumpWidget(_host(actions, onDone: () => done = true));
    await tester.pumpAndSettle();

    await tester.tap(find.text('跳过引导'));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(actions.completed, 1);
    expect(actions.permissionsAccepted, isFalse);
  });

  testWidgets('窄屏使用单列布局且不溢出', (tester) async {
    await _setSize(tester, const Size(390, 844));
    final actions = _FakeActions();
    await tester.pumpWidget(_host(actions, onDone: () {}));
    await tester.pumpAndSettle();
    expect(find.text('认识彼此'), findsOneWidget);
    expect(find.text('跳过'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.text('人设细节'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('从上次保存的步骤继续，并加载该步所需状态', (tester) async {
    await _setSize(tester, const Size(1200, 900));
    final actions = _FakeActions(
      const OnboardingDefaults(
        personaName: '哦鲸鲸',
        relationId: 'skill',
        relationLabel: '遵循 Skill 原设定',
        initialStep: 4,
      ),
    );
    await tester.pumpWidget(_host(actions, onDone: () {}));
    await tester.pumpAndSettle();
    expect(find.text('本机权限'), findsOneWidget);
    expect(actions.permissionLoads, 1);
    expect(find.text('文件读写（用户数据目录）'), findsOneWidget);
  });

  testWidgets('浏览器预览禁用外部通道并说明需桌面端', (tester) async {
    await _setSize(tester, const Size(1200, 900));
    final actions = _FakeActions(
      const OnboardingDefaults(
        personaName: '哦鲸鲸',
        relationId: 'skill',
        relationLabel: '遵循 Skill 原设定',
        initialStep: 2,
        externalChannelsAvailable: false,
        externalChannelsUnavailableReason: '浏览器预览不能保存聊天通道凭据，请在桌面端完成接入。',
      ),
    );
    await tester.pumpWidget(_host(actions, onDone: () {}));
    await tester.pumpAndSettle();
    expect(find.text('需桌面端'), findsNWidgets(5));
    expect(find.text('浏览器预览不能保存聊天通道凭据，请在桌面端完成接入。'), findsOneWidget);
    await tester.tap(find.text('QQ'));
    await tester.pump();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(actions.selectedChannel, 'local');
    expect(find.text('模型 API'), findsOneWidget);
  });

  testWidgets('暗色窄屏与 1.3 倍字号走完五步不溢出', (tester) async {
    await _setSize(tester, const Size(390, 844));
    final actions = _FakeActions();
    await tester.pumpWidget(
      _host(
        actions,
        onDone: () {},
        brightness: Brightness.dark,
        textScale: 1.3,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (var step = 0; step < 4; step++) {
      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '第 ${step + 2} 步溢出');
    }
    expect(find.text('本机权限'), findsOneWidget);
    expect(find.text('完成并开始使用'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('自定义 API 测试连接：成功/失败可读，改字段后清空结果', (tester) async {
    await _setSize(tester, const Size(1200, 900));
    final originalProbe = modelApiProbe;
    final originalKey = savedModelApiKey;
    addTearDown(() {
      modelApiProbe = originalProbe;
      savedModelApiKey = originalKey;
    });
    final calls =
        <({String baseUrl, String modelId, String apiKey})>[];
    modelApiProbe = ({
      required String baseUrl,
      required String modelId,
      String apiKey = '',
      Duration timeout = const Duration(seconds: 12),
    }) async {
      calls.add((baseUrl: baseUrl, modelId: modelId, apiKey: apiKey));
      return const ModelApiProbeResult(
        ok: true,
        message: '连接成功：模型 mock-model 返回正常。',
        httpStatus: 200,
        latency: Duration(milliseconds: 42),
      );
    };
    final actions = _FakeActions(const OnboardingDefaults(initialStep: 3));
    await tester.pumpWidget(_host(actions, onDone: () {}));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义 API'));
    await tester.pump();
    expect(find.text('测试连接'), findsOneWidget);

    await tester.ensureVisible(find.text('测试连接'));
    await tester.pump();
    await tester.tap(find.text('测试连接'));
    await tester.pump();
    expect(calls, isEmpty);
    expect(find.textContaining('请填写完整的 HTTP 或 HTTPS API 基础地址'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'https://api.example.com/v1');
    await tester.enterText(fields.at(1), 'mock-model');
    await tester.enterText(fields.at(2), 'sk-mock');
    await tester.ensureVisible(find.text('测试连接'));
    await tester.pump();
    await tester.tap(find.text('测试连接'));
    await tester.pump();
    await tester.pump();
    expect(calls.single.baseUrl, 'https://api.example.com/v1');
    expect(calls.single.modelId, 'mock-model');
    expect(calls.single.apiKey, 'sk-mock');
    expect(find.textContaining('连接成功：模型 mock-model 返回正常'), findsOneWidget);
    expect(find.textContaining('42 ms'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'https://api.example.com/v2');
    await tester.pump();
    expect(find.textContaining('连接成功'), findsNothing);

    modelApiProbe = ({
      required String baseUrl,
      required String modelId,
      String apiKey = '',
      Duration timeout = const Duration(seconds: 12),
    }) async => const ModelApiProbeResult(
      ok: false,
      message: '凭据被拒绝（HTTP 401）：请检查 API Key 是否正确、是否有该模型权限。',
      httpStatus: 401,
    );
    await tester.ensureVisible(find.text('测试连接'));
    await tester.pump();
    await tester.tap(find.text('测试连接'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('凭据被拒绝（HTTP 401）'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('自动来源说明本机 Magpie 网关依赖，并可检查网关连通性', (tester) async {
    await _setSize(tester, const Size(1200, 900));
    final originalProbe = modelApiProbe;
    addTearDown(() => modelApiProbe = originalProbe);
    final calls =
        <({String baseUrl, String modelId, String apiKey})>[];
    modelApiProbe = ({
      required String baseUrl,
      required String modelId,
      String apiKey = '',
      Duration timeout = const Duration(seconds: 12),
    }) async {
      calls.add((baseUrl: baseUrl, modelId: modelId, apiKey: apiKey));
      return const ModelApiProbeResult(
        ok: true,
        message: '连接成功：模型 group/ntars 返回正常。',
      );
    };
    final actions = _FakeActions(const OnboardingDefaults(initialStep: 3));
    await tester.pumpWidget(_host(actions, onDone: () {}));
    await tester.pumpAndSettle();
    expect(find.textContaining('127.0.0.1:3425'), findsOneWidget);
    expect(find.textContaining('需要本机已安装并运行 Magpie'), findsOneWidget);
    await tester.tap(find.text('检查本机网关'));
    await tester.pump();
    await tester.pump();
    expect(calls.single.baseUrl, 'http://127.0.0.1:3425/v1');
    expect(calls.single.modelId, 'group/ntars');
    expect(calls.single.apiKey, isEmpty);
    expect(find.textContaining('连接成功：模型 group/ntars 返回正常'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧自定义 API 地址不变、密钥留空时测试连接沿用已保存密钥', (tester) async {
    await _setSize(tester, const Size(1200, 900));
    final originalProbe = modelApiProbe;
    final originalKey = savedModelApiKey;
    addTearDown(() {
      modelApiProbe = originalProbe;
      savedModelApiKey = originalKey;
    });
    var readSaved = 0;
    savedModelApiKey = ({
      required String baseUrl,
      required String modelId,
    }) async {
      readSaved += 1;
      return 'saved-only-key';
    };
    String? seenKey;
    modelApiProbe = ({
      required String baseUrl,
      required String modelId,
      String apiKey = '',
      Duration timeout = const Duration(seconds: 12),
    }) async {
      seenKey = apiKey;
      return const ModelApiProbeResult(ok: true, message: '连接成功');
    };
    final actions = _FakeActions(
      const OnboardingDefaults(
        initialStep: 3,
        apiBaseUrl: 'https://api.example.com/v1',
        apiModelId: 'saved-model',
        apiKeyConfigured: true,
      ),
    );
    await tester.pumpWidget(_host(actions, onDone: () {}));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试连接'));
    await tester.pump();
    await tester.pump();
    expect(readSaved, 1);
    expect(seenKey, 'saved-only-key');
    expect(find.textContaining('连接成功'), findsOneWidget);
  });
}
