import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/design/dialog.dart';
import 'package:ondra/design/primitives.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-plugins/ui/plugins_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-plugins/ui/plugins_page.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ui/profile_config_io.dart';
import 'package:ondra/plugins/ondra-extensions/ondra-daily-life/ui/daily_life_pane.dart';

class _ExtensionsFixture extends PluginsClient {
  _ExtensionsFixture(this.description, {this.withProactive = false});

  final String description;
  final bool withProactive;

  @override
  List<OndraPluginInfo> get entries => [
    OndraPluginInfo(
      id: 'ondra-daily-life',
      name: '每日生活',
      version: '0.1.0',
      kind: 'plugin',
      group: 'extensions',
      layer: '扩展插件',
      desc: '管理角色的周课表、当天安排和日记。',
      packageDescription: description,
      builtIn: false,
      enabled: true,
      glyph: '',
      profileBacked: true,
    ),
    if (withProactive)
      for (final id in ['ondra-proactive-gate', 'ondra-proactive-reason'])
        OndraPluginInfo(
          id: id,
          name: id,
          version: '2.1.2',
          kind: 'plugin',
          group: 'extensions',
          layer: '扩展插件',
          desc: '',
          builtIn: false,
          enabled: true,
          glyph: '',
          profileBacked: true,
        ),
    const OndraPluginInfo(
      id: 'ondra-diary',
      name: '日记',
      version: '0.1.0',
      kind: 'plugin',
      group: 'extensions',
      layer: '扩展插件',
      desc: '按天查看日记',
      builtIn: false,
      enabled: true,
      glyph: '',
      profileBacked: true,
    ),
  ];
}

class _LifeFixture extends DshTransport implements DailyLifeTransport {
  _LifeFixture({this.personaId = 'xia-ningqi'});

  final String personaId;
  Completer<void>? waitForWeek;
  var enabled = true;
  var isLegacy = true;
  var autoSupplement = true;
  var supplementShared = false;
  var failNextSave = false;
  final requests = <Map<String, Object?>>[];
  var savedRules = <Map<String, dynamic>>[];

  @override
  Future<void> connect() async {}

  @override
  void stop() {}

  @override
  Stream<String> send(
    String text, {
    List<ChatAttachment> attachments = const [],
  }) => const Stream.empty();

  @override
  Future<Map<String, dynamic>> dailyLife(Map<String, Object?> request) async {
    requests.add(request);
    if (request['action'] == 'week') await waitForWeek?.future;
    switch (request['action']) {
      case 'view':
        return {
          'experiences': <Map<String, dynamic>>[
            {'time': '09:00', 'text': '发烧请假'},
          ],
          'chats': <Map<String, dynamic>>[
            {'role': 'user', 'text': '书还了吗？'},
            {'role': 'assistant', 'text': '还没，本来想今天去的。'},
          ],
        };
      case 'draft':
        return _draft([
          ...savedRules,
          {
            'id': 'model-book',
            'scope': 'date',
            'date': '2026-12-11',
            'title': '去还书',
            'place': '图书馆',
            'start': '09:00',
            'end': '10:00',
          },
        ]);
      case 'preview':
        return _draft((request['rules'] as List).cast<Map<String, dynamic>>());
      case 'save':
        if (failNextSave) {
          failNextSave = false;
          throw StateError('保存失败，请重试');
        }
        savedRules = (request['rules'] as List).cast<Map<String, dynamic>>();
        if (request['enable'] == true) isLegacy = false;
      case 'enable':
        if (isLegacy && savedRules.isEmpty && request['enabled'] == true) {
          throw StateError('请先保存一张生活表');
        }
        isLegacy = false;
        enabled = request['enabled'] as bool;
      case 'auto-supplement':
        autoSupplement = request['enabled'] as bool;
      case 'auto-supplement-sharing':
        supplementShared = request['enabled'] as bool;
    }
    return _week(savedRules);
  }

  Map<String, dynamic> _draft(List<Map<String, dynamic>> rules) => {
    'week': _week(rules),
    'conflicts': <Map<String, dynamic>>[],
  };

  Map<String, dynamic> _week(List<Map<String, dynamic>> rules) => {
    'personaId': personaId,
    'today': '2026-12-09',
    'nowMinute': 17 * 60 + 10,
    'autoSupplement': autoSupplement,
    'supplementShared': supplementShared,
    'mode': isLegacy
        ? 'legacy'
        : enabled
        ? 'enabled'
        : 'paused',
    'revision': enabled ? 1 : 2,
    'weekStart': '2026-12-07',
    'weekEnd': '2026-12-13',
    'rules': rules,
    'days': <Map<String, dynamic>>[
      for (var index = 0; index < 7; index++)
        {
          'date': '2026-12-${(index + 7).toString().padLeft(2, '0')}',
          'items': <Map<String, dynamic>>[
            for (final rule in rules)
              if ((rule['days'] as List?)?.contains(index + 1) == true ||
                  rule['date'] ==
                      '2026-12-${(index + 7).toString().padLeft(2, '0')}')
                {
                  ...rule,
                  'ruleId': rule['id'],
                  'startMinute': _minutes(rule['start'] as String),
                  'endMinute': _minutes(rule['end'] as String),
                  'status': rule['status'] ?? 'planned',
                },
          ],
        },
    ],
  };

  static int _minutes(String time) {
    final parts = time.split(':').map(int.parse).toList();
    return parts.first * 60 + parts.last;
  }
}

void main() {
  testWidgets('主动选题和每日生活分别读写，切换时不改主动联系总开关', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ondra-topic-switch-');
    final profile = File('${dir.path}/cordis.patch.yml')
      ..writeAsStringSync('''
- insert:
    - id: ondra-proactive-gate
      name: 'test-gate'
      config:
        enable: false
    - id: ondra-proactive-reason
      name: 'test-topics'
      config:
        cooldownHours: 24
''');
    final prev = debugProfileConfigFileOverride;
    debugProfileConfigFileOverride = profile.path;
    final plugins = _ExtensionsFixture('', withProactive: true);
    final life = _LifeFixture()..isLegacy = false;
    chatClient.useTransport(life);
    addTearDown(() {
      plugins.dispose();
      debugProfileConfigFileOverride = prev;
      dir.deleteSync(recursive: true);
    });
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: PluginsPage(client: plugins))),
    );
    await tester.pumpAndSettle();
    Finder toggle(String name) => find.descendant(
      of: find.byKey(ValueKey('ondra-$name')),
      matching: find.byType(OndraSwitch),
    );
    bool on(String name) => tester.widget<OndraSwitch>(toggle(name)).value;
    expect(on('daily-life'), isTrue);
    expect(on('proactive-gate'), isFalse);
    expect(on('proactive-reason'), isTrue);
    await tester.ensureVisible(toggle('proactive-reason'));
    await tester.tap(toggle('proactive-reason'));
    await tester.pumpAndSettle();
    expect(readPluginConfigField('ondra-proactive-reason', 'chatEnabled'), 'false');
    expect(readPluginConfigField('ondra-proactive-reason', 'cooldownHours'), '24');
    expect(life.requests.map((r) => r['action']), ['week']);
    expect(on('daily-life'), isTrue);
    final options = profile.readAsStringSync();
    await tester.ensureVisible(toggle('daily-life'));
    await tester.tap(toggle('daily-life'));
    await tester.pumpAndSettle();
    expect(on('daily-life'), isFalse);
    expect(on('proactive-reason'), isFalse);
    expect(on('proactive-gate'), isFalse);
    expect(profile.readAsStringSync(), options);
    await tester.pump(const Duration(seconds: 4));
  }, variant: const TargetPlatformVariant({TargetPlatform.windows, TargetPlatform.macOS}));

  testWidgets(
    '从原日程查看目标并补登记昨天的结果，不覆盖今天的同名安排',
    (tester) async {
      final life = _LifeFixture()
        ..isLegacy = false
        ..savedRules = [
          for (final date in ['2026-12-08', '2026-12-09'])
            {
              'id': '$date:radio',
              'title': '检修收音机',
              'place': '社团活动室',
              'goal': '让那台袖珍收音机每次打开都能稳稳出声',
              'date': date,
              'start': '14:00',
              'end': '15:30',
              'status': 'awaiting-result',
              'needsResult': true,
              'canReportResult': date == '2026-12-08',
            },
        ];
      chatClient.useTransport(life);
      final plugins = _ExtensionsFixture('');
      addTearDown(plugins.dispose);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: PluginsPage(client: plugins))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('ondra-daily-life')),
        matching: find.text('配置'),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('检修收音机').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('稳稳出声'), findsOneWidget);
      await tester.tap(find.text('登记结果'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '换了电池，现在能听了');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      final result = life.requests.singleWhere((r) => r['action'] == 'change');
      expect(result['resultFor'], '2026-12-08:radio');
      expect(result['text'], '换了电池，现在能听了');
      expect(result['success'], isTrue);
      expect(life.requests.last['action'], 'week');
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    '切人后丢弃迟到的课表，首次开启和已打开的日记不跟到另一个人',
    (tester) async {
      final previous = chatClient;
      final old = _LifeFixture()..waitForWeek = Completer<void>();
      final next = _LifeFixture(personaId: 'other')..isLegacy = false;
      ChatClient bind(_LifeFixture life) => ChatClient(
        transport: life,
        desktopScope: (
          id: life.personaId,
          database: '',
          emotionDatabase: '',
          original: false,
          sessions: () => <String>{},
        ),
      );
      final first = bind(old);
      final second = bind(next);
      final plugins = _ExtensionsFixture('');
      addTearDown(() {
        foregroundChat.value = previous;
        first.dispose();
        second.dispose();
        plugins.dispose();
      });
      foregroundChat.value = first;
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: PluginsPage(client: plugins))),
      );
      expect(old.requests.single['action'], 'week');
      foregroundChat.value = second;
      await tester.pumpAndSettle();
      old.waitForWeek!.complete();
      await tester.pumpAndSettle();
      final slider = find.byType(OndraSwitch).first;
      expect(tester.widget<OndraSwitch>(slider).value, isTrue);
      foregroundChat.value = first;
      await tester.pumpAndSettle();
      await tester.tap(slider);
      await tester.pumpAndSettle();
      expect(find.text('先添加或生成安排，保存后开启每日生活'), findsOneWidget);
      next.isLegacy = true;
      foregroundChat.value = second;
      await tester.pumpAndSettle();
      expect(next.requests.last, {'action': 'week'});
      expect(find.text('每日生活未开启，保存后可在插件列表开启'), findsOneWidget);
      await tester.tap(find.text('生活选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('日记'));
      await tester.pumpAndSettle();
      expect(next.requests.last['personaId'], next.personaId);
      expect(find.textContaining('书还了吗？'), findsOneWidget);
      foregroundChat.value = first;
      await tester.pumpAndSettle();
      expect(find.textContaining('书还了吗？'), findsNothing);
      expect(find.text('角色已经切换，请重新打开日记。'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    '直接配置每日生活只保存安排，列表开关按需启动',
    (tester) async {
      final transport = _LifeFixture();
      chatClient.useTransport(transport);
      final client = _ExtensionsFixture('');
      addTearDown(client.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PluginsPage(client: client)),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('配置').first);
      await tap(find.text('新增安排'));
      await tester.enterText(find.byType(TextField).first, '散步');
      await tester.enterText(find.byType(TextField).at(1), '公园');
      await tap(find.text('预览调整'));
      await tap(find.text('保存安排'));
      expect(transport.requests.last['enable'], isFalse);
      await tap(find.text('返回插件扩展'));
      final slider = find.byType(OndraSwitch).first;
      expect(tester.widget<OndraSwitch>(slider).value, isFalse);
      await tap(slider);
      expect(transport.requests.last['action'], 'enable');
      expect(transport.requests.last['enabled'], isTrue);
      expect(tester.widget<OndraSwitch>(slider).value, isTrue);
      await tester.pump(const Duration(seconds: 4));
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    '周课表同屏显示七天，模型草稿和手动调整共用保存流程',
    (tester) async {
      final transport = _LifeFixture();
      chatClient.useTransport(transport);
      final metadata = jsonDecode(
        File(
          'plugin-profile/node_modules/@ondra/cordis-plugin-ondra-daily-life/package.json',
        ).readAsStringSync(),
      ) as Map<String, dynamic>;
      final plugins = _ExtensionsFixture(metadata['description'] as String);
      addTearDown(plugins.dispose);
      tester.view.physicalSize = const Size(640, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final path = Platform.environment['ONDRA_LIFE_TEST_SNAPSHOT'];
      var family = 'Ahem';
      if (path != null && Platform.isWindows) {
        final font = File('C:/Windows/Fonts/msyh.ttc');
        if (font.existsSync()) {
          family = 'ChinesePreview';
          await tester.runAsync(() async {
            final loader = FontLoader(family)
              ..addFont(font.readAsBytes().then(ByteData.sublistView));
            await loader.load();
          });
        }
      }
      final capture = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: family),
          home: Scaffold(
            body: RepaintBoundary(
              key: capture,
              child: Material(
                color: Colors.white,
                child: PluginsPage(client: plugins),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Finder action(String id, String label) => find.descendant(
        of: find.byKey(ValueKey(id)),
        matching: find.text(label),
      );
      expect(find.text('插件扩展'), findsOneWidget);
      expect(find.text('常用功能'), findsOneWidget);
      expect(find.text('日常生活'), findsOneWidget);
      final slider = find.descendant(
        of: find.byKey(const ValueKey('ondra-daily-life')),
        matching: find.byType(OndraSwitch),
      );
      expect(tester.widget<OndraSwitch>(slider).value, isFalse);
      expect(find.text('打开'), findsNothing);
      await tester.tap(action('ondra-diary', '配置'));
      await tester.pumpAndSettle();
      expect(find.textContaining('书还了吗？'), findsOneWidget);
      expect(transport.requests.last, {
        'action': 'view',
        'date': '2026-12-09',
        'personaId': 'xia-ningqi',
      });
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(slider);
      await tester.pumpAndSettle();
      expect(find.text('先添加或生成安排，保存后开启每日生活'), findsOneWidget);
      await tester.tap(find.text('返回插件扩展'));
      await tester.pumpAndSettle();
      expect(tester.widget<OndraSwitch>(slider).value, isFalse);
      expect(
        transport.requests.map((req) => req['action']),
        isNot(contains('enable')),
      );
      expect(find.text('每日生活（ondra-daily-life）'), findsOneWidget);
      expect(find.textContaining('每天最多发起一次自动补充'), findsNothing);
      await tester.tap(find.text('高级管理'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ondra-daily-life'), findsNothing);
      await tester.tap(find.text('功能扩展'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('每日生活（ondra-daily-life）'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(OndraDialog, '每日生活（ondra-daily-life）'),
        findsOneWidget,
      );
      expect(find.textContaining('每天最多发起一次自动补充'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(slider);
      await tester.pumpAndSettle();
      expect(find.text('每日生活（ondra-daily-life）'), findsOneWidget);
      expect(find.text('周一'), findsOneWidget);
      expect(find.text('周日'), findsOneWidget);
      expect(find.text('生成本周日程'), findsOneWidget);
      await tester.tap(find.text('生活选项'));
      await tester.pumpAndSettle();
      final switches = find.byType(OndraSwitch);
      expect(tester.widget<OndraSwitch>(switches.at(0)).value, isTrue);
      expect(tester.widget<OndraSwitch>(switches.at(1)).value, isFalse);
      await tester.tap(switches.at(0));
      await tester.pumpAndSettle();
      expect(transport.autoSupplement, isFalse);
      expect(transport.requests.last, {
        'action': 'auto-supplement',
        'personaId': 'xia-ningqi',
        'weekStart': '2026-12-07',
        'revision': 1,
        'enabled': false,
      });
      await tester.tap(find.text('生活选项'));
      await tester.pumpAndSettle();
      await tester.tap(switches.at(1));
      await tester.pumpAndSettle();
      expect(transport.supplementShared, isTrue);
      await tester.tap(find.text('新增安排'));
      await tester.pumpAndSettle();
      expect(find.text('17:30'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), '专业课');
      await tester.enterText(find.byType(TextField).at(1), '学校');
      await tester.tap(find.text('预览调整'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存并开启'));
      await tester.pumpAndSettle();
      expect(
        transport.requests.map((request) => request['action']),
        isNot(contains('draft')),
      );
      expect(transport.requests.last['enable'], isTrue);
      expect(find.text('专业课'), findsOneWidget);
      await tester.tap(find.text('用模型调整'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '周五上午加一个还书安排');
      await tester.pump();
      await tester.tap(find.text('生成草稿'));
      await tester.pumpAndSettle();
      expect(find.text('去还书'), findsOneWidget);
      expect(find.text('草稿预览'), findsOneWidget);
      transport.failNextSave = true;
      await tester.tap(find.text('保存安排'));
      await tester.pumpAndSettle();
      expect(find.text('保存失败，请重试'), findsOneWidget);
      expect(find.text('去还书'), findsOneWidget);
      await tester.tap(find.text('保存安排'));
      await tester.pumpAndSettle();
      expect(
        transport.savedRules.map((rule) => rule['title']),
        contains('去还书'),
      );

      await tester.tap(find.text('去还书'));
      await tester.pumpAndSettle();
      expect(find.text('调整安排'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), '去图书馆还书');
      await tester.tap(find.text('预览调整'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存安排'));
      await tester.pumpAndSettle();
      expect(transport.savedRules.last['title'], '去图书馆还书');

      final saturday = tester.getRect(find.byKey(const ValueKey('2026-12-12')));
      await tester.tapAt(saturday.topCenter + const Offset(0, 36));
      await tester.pumpAndSettle();
      expect(find.text('新增安排'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), '买水果');
      await tester.enterText(find.byType(TextField).at(1), '超市');
      await tester.pump();
      await tester.tap(find.text('预览调整'));
      await tester.pumpAndSettle();
      expect(find.text('买水果'), findsOneWidget);
      await tester.tap(find.text('保存安排'));
      await tester.pumpAndSettle();
      expect(transport.savedRules.last['date'], '2026-12-12');
      if (path != null) {
        await tester.runAsync(() async {
          final boundary =
              capture.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage();
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          await File(path).writeAsBytes(bytes.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.tap(find.text('返回插件扩展'));
      await tester.pumpAndSettle();
      expect(tester.widget<OndraSwitch>(slider).value, isTrue);
      await tester.tap(slider);
      await tester.pumpAndSettle();
      expect(transport.requests.last, {
        'action': 'enable',
        'personaId': 'xia-ningqi',
        'weekStart': '2026-12-07',
        'revision': 1,
        'enabled': false,
      });
      expect(transport.enabled, isFalse);
      await tester.tap(action('ondra-daily-life', '配置'));
      await tester.pumpAndSettle();
      expect(find.text('生活运行已暂停'), findsOneWidget);
      expect(find.text('买水果'), findsOneWidget);
      await tester.tap(find.text('生活选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('日记'));
      await tester.pumpAndSettle();
      expect(find.textContaining('书还了吗？'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('返回插件扩展'));
      await tester.pumpAndSettle();
      expect(tester.widget<OndraSwitch>(slider).value, isFalse);
      await tester.tap(slider);
      await tester.pumpAndSettle();
      expect(transport.enabled, isTrue);
      expect(transport.requests.last['revision'], 2);
      expect(find.text('周一'), findsNothing);
      expect(tester.widget<OndraSwitch>(slider).value, isTrue);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets('安卓周表大字刻度完整，键盘可打开日记并在退出后直接重开', (tester) async {
    final previous = chatClient;
    final life = _LifeFixture()..isLegacy = false;
    final client = ChatClient(
      transport: life,
      desktopScope: (
        id: life.personaId,
        database: '',
        emotionDatabase: '',
        original: false,
        sessions: () => <String>{},
      ),
    );
    foregroundChat.value = client;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.35;
    addTearDown(() {
      foregroundChat.value = previous;
      client.dispose();
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final path = Platform.environment['ONDRA_LIFE_TEST_SNAPSHOT'];
    var family = 'Ahem';
    if (path != null && Platform.isWindows) {
      final font = File('C:/Windows/Fonts/msyh.ttc');
      if (font.existsSync()) {
        family = 'ChinesePreview';
        await tester.runAsync(() async {
          final loader = FontLoader(family)
            ..addFont(font.readAsBytes().then(ByteData.sublistView));
          await loader.load();
        });
      }
    }
    final capture = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: family),
        home: Scaffold(
          body: RepaintBoundary(
            key: capture,
            child: const DailyLifePane(desktopSettings: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (path != null) {
      await tester.runAsync(() async {
        final boundary =
            capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await File(path).writeAsBytes(bytes.buffer.asUint8List());
        image.dispose();
      });
    }
    final monday = tester.getRect(find.byKey(const ValueKey('2026-12-07')));
    for (var hour = 8; hour < 20; hour++) {
      final tick = find.text('${hour.toString().padLeft(2, '0')}:00');
      final label = tester.renderObject<RenderParagraph>(tick);
      expect(
        label.getMaxIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(label.size.width),
      );
      expect(tester.getRect(tick).right, lessThanOrEqualTo(monday.left));
    }

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    Future<void> reach(Finder target) async {
      for (var i = 0; i < 10; i++) {
        await press(LogicalKeyboardKey.tab);
        final data = tester.getSemantics(target).getSemanticsData();
        if (data.flagsCollection.isFocused.toBoolOrNull() == true) {
          expect(data.flagsCollection.isButton, true);
          expect(data.flagsCollection.isHidden, false);
          expect(target.hitTestable(), findsOneWidget);
          return;
        }
      }
      fail('键盘未到达 $target');
    }

    final options = find.text('生活选项');
    await reach(options);
    await press(LogicalKeyboardKey.enter);
    await reach(find.text('日记'));
    await press(LogicalKeyboardKey.enter);
    expect(find.text('2026-12-09'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(options.hitTestable())).hasPrimaryFocus,
      true,
    );
    await press(LogicalKeyboardKey.enter);
    await tester.tap(find.text('日记'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(options.hitTestable())).hasPrimaryFocus,
      true,
    );
    expect(life.requests.map((r) => r['action']), ['week', 'view', 'view']);
    expect(life.requests.last['date'], '2026-12-09');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
