import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/app/i18n.dart';
import 'package:ondra/design/theme.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-guide/ui/guide_page.dart';

import 'support/form_factor.dart';

/// 教程内容要与真实三栏布局一致：聊天住在中栏，右栏是状态面板。
/// 这里同时锁住中英两份文案，防止改了一边忘了另一边。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpGuide(WidgetTester tester) async {
    tester.view.physicalSize = const Size(960, 660);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ondraTheme(Brightness.light),
        home: const Scaffold(body: GuidePage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('桌面教程把聊天指向中栏、把右栏说成状态面板', (tester) async {
    addTearDown(() => OndraI18n.instance.load('zh'));
    await tester.runAsync(() => OndraI18n.instance.load('zh'));
    await pumpGuide(tester);
    expect(find.textContaining('右栏是跟 TA 说话的地方'), findsNothing);
    expect(find.textContaining('直接在右栏底部输入'), findsNothing);
    expect(find.textContaining('中栏是页面内容，右栏是状态面板'), findsOneWidget);
    expect(find.textContaining('设置 → 关于空谷 → 问题反馈'), findsOneWidget);

    await tester.tap(find.text('怎么开始一次对话'));
    await tester.pumpAndSettle();
    expect(find.textContaining('左栏选「聊天」，在中栏底部输入'), findsOneWidget);
    expect(find.textContaining('直接在右栏底部输入'), findsNothing);
  }, variant: desktopFormFactor);

  testWidgets('英文界面显示对应译文，不混入旧右栏说明', (tester) async {
    addTearDown(() => OndraI18n.instance.load('zh'));
    await tester.runAsync(() => OndraI18n.instance.load('en'));
    await pumpGuide(tester);
    expect(find.text('What the three columns are'), findsOneWidget);
    expect(find.textContaining('right column is the status panel'), findsOneWidget);
    expect(find.textContaining('右栏'), findsNothing);

    await tester.tap(find.text('How to start a conversation'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('type at the bottom of the middle column'),
      findsOneWidget,
    );
    expect(
      find.textContaining('type at the bottom of the right column'),
      findsNothing,
    );
  }, variant: desktopFormFactor);
}
