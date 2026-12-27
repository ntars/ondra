import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/design/motion.dart';
import 'package:ondra/design/reveal.dart';

void main() {
  testWidgets('减少动画时 OndraReveal 直接返回原组件，不挂 Animate', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: OndraReveal(child: Text('列表项')),
        ),
      ),
    );
    expect(find.text('列表项'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(OndraReveal), matching: find.byType(FadeTransition)),
      findsNothing,
    );
  });

  testWidgets('动画开启时按索引错峰淡入并最终落位', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: false),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: OndraReveal(index: 2, child: Text('列表项')),
        ),
      ),
    );
    final fadeFinder = find.descendant(
      of: find.byType(OndraReveal),
      matching: find.byType(FadeTransition),
    );
    expect(fadeFinder, findsOneWidget);
    await tester.pumpAndSettle();
    final fade = tester.widget<FadeTransition>(fadeFinder);
    expect(fade.opacity.value, 1);
    expect(find.text('列表项'), findsOneWidget);
  });

  test('OndraMotion 时长令牌保持正数', () {
    expect(OndraMotion.panel.inMilliseconds, greaterThan(0));
    expect(OndraMotion.decel, isA<Curve>());
  });
}
