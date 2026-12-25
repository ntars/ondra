import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/app/bundled_runtime.dart';
import 'package:ondra/app/data_maintenance.dart';
import 'package:ondra/app/keychain.dart';
import 'package:ondra/app/model_api_connection_io.dart';
import 'package:ondra/app/prefs.dart';
import 'package:ondra/app/runtime_seed.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-onboarding/ui/onboarding_actions.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-onboarding/ui/onboarding_model.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-plugins/ui/profile_plugins.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-plugins/ui/profile_plugins_io.dart'
    show debugProfileFileOverride;
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/profile_config.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/profile_config_io.dart'
    show debugProfileConfigFileOverride;

const _fixture = '''
- insert:
    - id: ondra-persona-vars
      name: '@ondra/cordis-plugin-ondra-persona-vars'
      config:
        user-address: ''
        tone-level: 50
    - id: ondra-dialogue
      name: '@ondra/cordis-plugin-ondra-dialogue'
      config:
        max-tokens: 800
    - id: ondra-emotion
      name: '@ondra/cordis-plugin-ondra-emotion'
      config:
        express-level: subtle
    - id: ondra-rhythm
      name: '@ondra/cordis-plugin-ondra-rhythm'
      config:
        enable: true
    - id: bot-core
      name: '@ondra/cordis-plugin-ondra-bot-core'
    - id: bot-qq
      name: '@ondra/cordis-plugin-ondra-bot-qq'
      disabled: true
      config:
        httpBase: http://127.0.0.1:5700
        selfId: ''
        accessToken: legacy-token
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late File patch;
  late Directory profileSeed;
  late DefaultOnboardingActions actions;

  const qqConnection = OnboardingConnection(
    channelId: 'bot-qq',
    modelMode: 'custom',
    baseUrl: 'https://api.example.com/v1',
    modelId: 'ondra-test-model',
    apiKey: 'sk-test',
    channelValues: {'httpBase': 'http://127.0.0.1:5700', 'selfId': '12345'},
    channelSecrets: {'accessTokenRef': 'qq-token'},
  );

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ondra_onboarding_actions_');
    final dshHome = '${tmp.path}/dsh';
    // 源码检出时不一定有随包内核。入口文件只供探测，配置仍走首次铺设，
    // 后续引导、通道回滚与偏好读取都使用这份临时档案。
    final runtime = '${tmp.path}/runtime/${Platform.operatingSystem}-test';
    File('$runtime/node').createSync(recursive: true);
    File('$runtime/dsh/lib/bin.js').createSync(recursive: true);
    profileSeed = Directory('$runtime/profile')..createSync();
    File('${profileSeed.path}/cordis.patch.yml').writeAsStringSync(_fixture);
    debugResetBundledRuntime();
    final seed = IOOverrides.runZoned(
      () => seedRuntimeProfile(dshHome: dshHome),
      getCurrentDirectory: () => tmp,
    );
    expect(seed.outcome, RuntimeSeedOutcome.seeded, reason: seed.error);
    patch = File('${seed.targetPath}/cordis.patch.yml');
    setPrefHome(tmp.path);
    Keychain.debugDshHomeOverride = dshHome;
    debugProfileConfigFileOverride = patch.path;
    debugProfileFileOverride = patch.path;
    dataMaintenance.pause = () async {};
    dataMaintenance.resume = () async {};
    dataMaintenance.reload = () async {};
    actions = DefaultOnboardingActions(seedHome: dshHome, dshHome: dshHome);
  });

  tearDown(() {
    debugResetBundledRuntime();
    setPrefHome(null);
    Keychain.debugDshHomeOverride = null;
    debugProfileConfigFileOverride = null;
    debugProfileFileOverride = null;
    dataMaintenance.pause = null;
    dataMaintenance.resume = null;
    dataMaintenance.reload = null;
    tmp.deleteSync(recursive: true);
  });

  test('真实动作把基础设置、人设细节、进度与完成标记落到隔离目录', () async {
    final defaults = await actions.loadDefaults();
    expect(defaults.initialStep, 0);
    expect(defaults.externalChannelsAvailable, isTrue);

    final basics = await actions.saveBasics(
      OnboardingBasics(
        userAddress: '小满',
        nickname: '阿满',
        relationId: defaults.relationId,
        relationCustom: defaults.relationCustom,
      ),
    );
    expect(basics.ok, isTrue, reason: basics.message);
    expect(readProfileConfigField('persona-vars', 'user-address'), '小满');
    expect(readPref('onboarding.user-address'), '小满');
    expect(readPref('persona.nickname'), '阿满');
    expect(readPref('onboarding.step'), '1');

    final details = await actions.saveDetails(
      const OnboardingDetails(
        toneLevel: 75,
        replyLength: '2',
        emotionLevel: 'open',
        splitMessages: false,
      ),
    );
    expect(details.ok, isTrue, reason: details.message);
    expect(readProfileConfigField('persona-vars', 'tone-level'), '75');
    expect(readPluginConfigField('ondra-rhythm', 'enable'), 'false');
    expect(readProfileConfigField('dialogue', 'max-tokens'), '8192');
    expect(readProfileConfigField('emotion', 'express-level'), 'open');
    expect(readPref('onboarding.step'), '2');
    expect(readPref('onboarding.pending-apply'), '1');

    final channel = await actions.selectChannel('bot-qq');
    expect(channel.ok, isTrue, reason: channel.message);
    expect(readPref('onboarding.channel'), 'bot-qq');
    expect(readPref('onboarding.step'), '3');

    final connection = await actions.saveConnection(qqConnection);
    expect(connection.ok, isTrue, reason: connection.message);
    expect(readPref('onboarding.step'), '4');
    expect(readPref('onboarding.pending-apply'), '0');

    // QQ 通道：凭据写进钥匙串引用、旧明文字段被清掉、插件被启用。
    final ref = readPluginConfigField('bot-qq', 'accessTokenRef');
    expect(ref, startsWith('ONDRA_PLUGIN_'));
    expect(await Keychain.read(ref!), 'qq-token');
    expect(readPluginConfigField('bot-qq', 'accessToken'), isNull);
    expect(readPluginConfigField('bot-qq', 'selfId'), '12345');
    final plugins = await readProfilePlugins();
    expect(plugins.firstWhere((p) => p.id == 'bot-qq').enabled, isTrue);

    // 模型补丁与密钥都落在注入的 dshHome 下。
    final model = ModelApiConnection.load('${tmp.path}/dsh');
    expect(model?.baseUrl, 'https://api.example.com/v1');
    expect(model?.modelId, 'ondra-test-model');
    expect(await Keychain.read(model!.credentialRef), 'sk-test');
    expect(
      File('${tmp.path}/dsh/magpie-user-api.patch.yml').existsSync(),
      isTrue,
    );

    final done = await actions.complete(permissionsAccepted: true);
    expect(done.ok, isTrue);
    expect(readPref('onboarding.permission-consent'), '1');
    expect(readPref('onboarding.step'), '0');
  });

  test('随包配置缺失时保留当前步骤且不写入凭据，恢复后可重试', () async {
    final channel = await actions.selectChannel('bot-qq');
    expect(channel.ok, isTrue, reason: channel.message);
    final before = patch.readAsStringSync();
    // 用户档案仍在，只移开临时运行时中的配置种子。
    final offline = profileSeed.renameSync('${tmp.path}/offline-profile');
    final rejected = await actions.saveConnection(qqConnection);
    expect(rejected.ok, isFalse);
    expect(rejected.message, contains('本机内核配置尚未就绪'));
    expect(readPref('onboarding.step'), '3');
    expect(patch.readAsStringSync(), before);
    expect(File('${tmp.path}/dsh/.credentials.yaml').existsSync(), isFalse);
    expect(ModelApiConnection.load('${tmp.path}/dsh'), isNull);

    offline.renameSync(profileSeed.path);
    final saved = await actions.saveConnection(qqConnection);
    expect(saved.ok, isTrue, reason: saved.message);
    expect(readPref('onboarding.step'), '4');
    final ref = readPluginConfigField('bot-qq', 'accessTokenRef');
    expect(await Keychain.read(ref!), 'qq-token');
  });

  test('模型保存失败时回滚通道配置与钥匙串引用', () async {
    final before = patch.readAsStringSync();
    final result = await actions.saveConnection(
      const OnboardingConnection(
        channelId: 'bot-qq',
        modelMode: 'custom',
        baseUrl: 'not-a-url',
        modelId: 'ondra-test-model',
        apiKey: 'sk-test',
        channelValues: {'httpBase': 'http://127.0.0.1:5700', 'selfId': '999'},
        channelSecrets: {'accessTokenRef': 'qq-token'},
      ),
    );
    expect(result.ok, isFalse);
    expect(result.message, contains('API 基础地址'));
    expect(patch.readAsStringSync(), before);
    expect(readPref('onboarding.step'), '');
    final plugins = await readProfilePlugins();
    expect(plugins.firstWhere((p) => p.id == 'bot-qq').enabled, isFalse);
    expect(readPluginConfigField('bot-qq', 'accessToken'), isNotNull);
    expect(
      File('${tmp.path}/dsh/magpie-user-api.patch.yml').existsSync(),
      isFalse,
    );
    // 没有遗留新的 ONDRA_PLUGIN_* 引用。
    final credentials = File('${tmp.path}/dsh/.credentials.yaml');
    if (credentials.existsSync()) {
      expect(credentials.readAsStringSync(), isNot(contains('ONDRA_PLUGIN_')));
    }
  });

  test('续接引导时从整条切回分条，保留连发等待和消息间隔', () async {
    writePluginConfigFields('ondra-rhythm', {
      'maxMessages': 1,
      'replyWait': 'patient',
      'charsPerSecond': 12,
    });
    final before = await actions.loadDefaults();
    expect(before.splitMessages, isFalse);
    final result = await actions.saveDetails(
      const OnboardingDetails(
        toneLevel: 50,
        replyLength: '1',
        emotionLevel: 'subtle',
        splitMessages: true,
      ),
    );
    expect(result.ok, isTrue, reason: result.message);
    final resumed = await actions.loadDefaults();
    expect(resumed.initialStep, 2);
    expect(resumed.splitMessages, isTrue);
    expect(readPluginConfigField('ondra-rhythm', 'maxMessages'), '3');
    expect(readPluginConfigField('ondra-rhythm', 'replyWait'), 'patient');
    expect(readPluginConfigField('ondra-rhythm', 'charsPerSecond'), '12');
  });

  test('跳过完成时补刷新此前保存的人设设置', () async {
    var resumed = 0;
    dataMaintenance.resume = () async {
      resumed += 1;
    };
    final defaults = await actions.loadDefaults();
    await actions.saveBasics(
      OnboardingBasics(
        userAddress: '',
        nickname: '',
        relationId: defaults.relationId,
        relationCustom: defaults.relationCustom,
      ),
    );
    await actions.saveDetails(
      const OnboardingDetails(
        toneLevel: 50,
        replyLength: '1',
        emotionLevel: 'subtle',
        splitMessages: true,
      ),
    );
    expect(readPref('onboarding.pending-apply'), '1');

    final result = await actions.complete(permissionsAccepted: false);
    expect(result.ok, isTrue);
    expect(resumed, 1);
    expect(readPref('onboarding.pending-apply'), '0');
    expect(readPref('onboarding.step'), '0');
    expect(readPref('onboarding.permission-consent'), '0');
  });
}
