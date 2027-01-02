import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/app/keychain.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/reply_window.dart';
import 'package:ondra/design/dialog.dart';
import 'package:ondra/design/primitives.dart' show OndraSwitch;
import 'package:ondra/plugins/ondra-core/ondra-ui/contracts/plugin_config_catalog.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-plugins/ui/plugin_config_dialog.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-plugins/ui/plugin_options.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/profile_config_io.dart';

void main() {
  late Directory temp;
  late File profile;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('ondra-plugin-controls-');
    profile = File('${temp.path}/cordis.patch.yml')
      ..writeAsStringSync('''
- insert:
    - id: ondra-rhythm
      name: 'test-rhythm'
      config:
        max-messages: 4
        maxCharsPerMessage: 40
    - id: bot-wechat-claw
      name: 'test-bridge'
      disabled: true
      config:
        note: keep
''');
    debugProfileConfigFileOverride = profile.path;
    Keychain.debugDshHomeOverride = temp.path;
  });

  tearDown(() {
    debugProfileConfigFileOverride = null;
    Keychain.debugDshHomeOverride = null;
    temp.deleteSync(recursive: true);
  });

  Future<void> rhythm(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PluginConfigDialog(
            id: 'ondra-rhythm',
            spec: pluginConfigCatalog['ondra-rhythm']!,
          ),
        ),
      ),
    );
  }

  Future<void> choose(WidgetTester tester, String label) async {
    final option = find.text(label);
    await tester.ensureVisible(option);
    await tester.tap(option);
    await tester.pumpAndSettle();
  }

  bool selected(WidgetTester tester, String label) => tester
      .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
      .selected;

  testWidgets('等待、分条和显示间隔一起保存，错误输入不写半份配置', (tester) async {
    await rhythm(tester);
    expect(selected(tester, '稍等 2 秒'), isTrue);
    expect(selected(tester, '4 条'), isTrue);
    expect(selected(tester, '适中'), isTrue);
    final size = find.widgetWithText(TextField, '每条目标字数');
    expect(size, findsNothing);
    await choose(tester, '耐心等 5 秒');
    await choose(tester, '2 条');
    await choose(tester, '慢');
    await choose(tester, '高级设置');
    await tester.enterText(size, '9');
    await choose(tester, '保存设置');
    expect(find.textContaining('10–120'), findsOneWidget);
    expect(ReplyWait.read(), ReplyWait.brief);
    expect(readPluginConfigField('ondra-rhythm', 'maxCharsPerMessage'), '40');
    await tester.enterText(size, '24');
    await choose(tester, '保存设置');
    expect(ReplyWait.read(), ReplyWait.patient);
    expect(readPluginConfigField('ondra-rhythm', 'maxMessages'), '2');
    expect(readPluginConfigField('ondra-rhythm', 'max-messages'), isNull);
    expect(readPluginConfigField('ondra-rhythm', 'charsPerSecond'), '3');
    expect(readPluginConfigField('ondra-rhythm', 'maxCharsPerMessage'), '24');
    expect(readPluginConfigField('bot-wechat-claw', 'note'), 'keep');
  });

  testWidgets('原先关闭分条的用户继续整条，开启时同步旧开关并保留自定义速度', (tester) async {
    profile.writeAsStringSync(
      profile.readAsStringSync().replaceFirst(
        'max-messages: 4',
        'enable: false\n        maxMessages: 4\n        charsPerSecond: 8',
      ),
    );
    await rhythm(tester);
    expect(selected(tester, '整条'), isTrue);
    expect(find.text('消息间隔'), findsNothing);
    expect(find.text('高级设置'), findsNothing);
    await choose(tester, '3 条');
    expect(selected(tester, '适中'), isTrue);
    await choose(tester, '立即');
    await choose(tester, '保存设置');
    expect(ReplyWait.read(), ReplyWait.immediate);
    expect(readPluginConfigField('ondra-rhythm', 'enable'), 'true');
    expect(readPluginConfigField('ondra-rhythm', 'maxMessages'), '3');
    expect(readPluginConfigField('ondra-rhythm', 'charsPerSecond'), '8');
  });

  testWidgets('关闭夜间放慢会隐藏时段，关闭分条不会误改等待', (tester) async {
    await rhythm(tester);
    await choose(tester, '高级设置');
    final night = find.widgetWithText(TextField, '深夜开始');
    expect(night, findsOneWidget);
    final toggle = find.byType(OndraSwitch);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(night, findsNothing);
    await choose(tester, '整条');
    await choose(tester, '保存设置');
    expect(readPluginConfigField('ondra-rhythm', 'enable'), 'false');
    expect(readPluginConfigField('ondra-rhythm', 'maxMessages'), '1');
    expect(ReplyWait.read(), ReplyWait.brief);
  });

  testWidgets('引导和设置共用分条上限，重新开启会保留多条偏好并解除整条限制', (tester) async {
    expect(setReplySplitting(false).ok, isTrue);
    expect(replyMessageLimit, 1);
    expect(setReplySplitting(true).ok, isTrue);
    expect(replyMessageLimit, 4);

    await rhythm(tester);
    expect(selected(tester, '4 条'), isTrue);
    await choose(tester, '耐心等 5 秒');
    await choose(tester, '整条');
    await choose(tester, '保存设置');
    expect(replyMessageLimit, 1);

    expect(setReplySplitting(true).ok, isTrue);
    expect(replyMessageLimit, 3);
    expect(readPluginConfigField('ondra-rhythm', 'enable'), 'true');
    expect(readPluginConfigField('ondra-rhythm', 'maxMessages'), '3');
    expect(readPluginConfigField('ondra-rhythm', 'max-messages'), isNull);
    expect(ReplyWait.read(), ReplyWait.patient);
  });

  testWidgets('主动联系频率写入档位和间隔，保留独立的免打扰设置', (tester) async {
    profile.writeAsStringSync('''
- insert:
    - id: ondra-proactive-gate
      name: 'test-gate'
      config:
        enable: false
    - id: ondra-proactive-quota
      name: 'test-quota'
      config:
        min-interval-minutes: 30
''');
    const id = 'ondra-proactive-quota';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PluginConfigDialog(id: id, spec: pluginConfigCatalog[id]!),
        ),
      ),
    );
    final interval = find.widgetWithText(TextField, '两次联系至少间隔（分钟）');
    expect(tester.widget<TextField>(interval).controller!.text, '30');
    await tester.tap(find.text('1 次'));
    await tester.enterText(interval, '120');
    await tester.tap(find.text('保存设置'));
    await tester.pumpAndSettle();
    expect(readPluginConfigField(id, 'profile'), 'slow');
    expect(readPluginConfigField(id, 'minIntervalMinutes'), '120');
    expect(readPluginConfigField(id, 'min-interval-minutes'), isNull);
    expect(readPluginConfigField('ondra-proactive-gate', 'enable'), 'false');
  });

  testWidgets(
    '桌面弹窗内切换表达强度，取消不写入，保存后再次打开仍选中',
    (tester) async {
      profile.writeAsStringSync('''
- insert:
    - id: ondra-emotion
      name: '@ondra/cordis-plugin-ondra-emotion'
      config:
        express-level: subtle
        breath: true
''');
      final before = profile.readAsStringSync();
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final host = tester.element(find.byType(Scaffold));
      Future<void> open() async {
        OndraDialog.show<bool>(
          host,
          PluginConfigDialog(
            id: 'ondra-emotion',
            spec: pluginConfigCatalog['ondra-emotion']!,
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      bool selected(String label) => tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
          .selected;

      await open();
      expect(selected('有起伏就表现'), isTrue);
      await tap('明显时才表现');
      expect(selected('明显时才表现'), isTrue);
      await tap('取消');
      expect(profile.readAsStringSync(), before);
      await open();
      await tap('明显时才表现');
      await tap('保存设置');
      expect(find.byType(PluginConfigDialog), findsNothing);
      expect(readPluginConfigField('ondra-emotion', 'expressLevel'), 'open');
      expect(readPluginConfigField('ondra-emotion', 'breath'), 'true');
      await open();
      expect(selected('明显时才表现'), isTrue);
      await tap('有起伏就表现');
      await tap('保存设置');
      expect(readPluginConfigField('ondra-emotion', 'expressLevel'), 'subtle');
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets('配置尚未启用的微信桥，密钥只经凭据引用交给内核', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PluginConfigDialog(
            id: 'bot-wechat-claw',
            spec: pluginConfigCatalog['bot-wechat-claw']!,
          ),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '本机桥接地址'),
      'http://127.0.0.1:9900',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '桥接令牌'),
      'fixture-only-token',
    );
    await tester.tap(find.text('保存设置'));
    await tester.pumpAndSettle();

    final ref = readPluginConfigField('bot-wechat-claw', 'tokenRef');
    expect(ref, startsWith('ONDRA_PLUGIN_'));
    expect(await Keychain.read(ref!), 'fixture-only-token');
    expect(profile.readAsStringSync(), isNot(contains('fixture-only-token')));
    expect(profile.readAsStringSync(), contains('disabled: true'));
    expect(
      readPluginConfigField('bot-wechat-claw', 'bridgeBase'),
      'http://127.0.0.1:9900',
    );
  });
}
