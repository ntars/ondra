import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/design/theme.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/relationship_reading.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/desktop_emotion_chart.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_body.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_types.dart';

/// 状态快照由外层提供，关系读数与聊天栏共用。窄栏和宽栏都要保留真实读数。
Widget host(StatusSnapshot? snapshot, {bool narrow = false}) => MaterialApp(
  theme: ondraTheme(Brightness.light),
  home: Scaffold(
    body: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: StatusBody(snapshot: snapshot, narrow: narrow),
      ),
    ),
  ),
);

void main() {
  final load = relationshipLoader;
  tearDown(() => relationshipLoader = load);

  testWidgets('旧档只显示信任，离开再打开空档不沿用上个角色的进展', (tester) async {
    relationshipLoader = () async => const RelationshipReading(
      stage: 2,
      stageLabel: '熟络',
      trust: 0.32,
      knownDays: 7,
      at: null,
    );
    await tester.pumpWidget(host(StatusSnapshot.empty));
    await tester.pumpAndSettle();
    for (final label in ['熟络', '2 / 5', '已记录 7 天', '信任', '32%']) {
      expect(find.text(label), findsOneWidget);
    }
    for (final missing in ['熟悉', '好感', '亲密']) {
      expect(find.text(missing), findsNothing);
    }

    await tester.pumpWidget(const SizedBox.shrink());
    relationshipLoader = () async => null;
    await tester.pumpWidget(host(StatusSnapshot.empty, narrow: true));
    await tester.pumpAndSettle();
    expect(find.text('暂无记录'), findsOneWidget);
    expect(find.text('熟络'), findsNothing);
    expect(find.text('32%'), findsNothing);
    expect(find.text('0%'), findsNothing);
  });

  testWidgets('数据库读数为零但存在查询错误时，告警仍显示', (tester) async {
    const snap = StatusSnapshot(
      facts: 0,
      raws: 0,
      links: 0,
      archived: 0,
      rawsLastDay: 0,
      sessions: 0,
      plugins: 0,
      dbBytes: 0,
      backupCount: 0,
      backupBytes: 0,
      sources: [],
      metrics: [
        MetricReading(label: '记忆', hint: '测试', value: '0 条'),
        MetricReading(label: '活跃', hint: '测试', value: '0 条'),
        MetricReading(label: '沉淀', hint: '测试', value: '—'),
      ],
      note: '数据库读取异常（以下读数可能不是真实数据）：database disk image is malformed',
    );

    await tester.pumpWidget(host(snap));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('database disk image is malformed'),
      findsOneWidget,
    );
  });

  testWidgets('重复度把「几条事实」和「几件不同的事」并排显示', (tester) async {
    const snap = StatusSnapshot(
      facts: 7,
      raws: 30,
      links: 2,
      archived: 0,
      rawsLastDay: 4,
      sessions: 1,
      plugins: 79,
      dbBytes: 1024,
      backupCount: 1,
      backupBytes: 2048,
      sources: [],
      metrics: [
        MetricReading(
          label: '记忆',
          hint: '2 条关联把它们连成网',
          value: '7 条',
          ratio: 0.02,
        ),
        MetricReading(
          label: '重复度',
          hint: '2 条在重复已经知道的说法',
          value: '7 条 / 5 件',
          ratio: 0.28,
        ),
      ],
    );

    await tester.pumpWidget(host(snap));
    await tester.pumpAndSettle();

    // 两个数字必须同时在场：只显示 7 会让人以为记住了七件事，
    // 只显示 5 又会让人以为库里有五行。
    expect(find.textContaining('7 条 / 5 件'), findsOneWidget);
    expect(find.textContaining('2 条在重复'), findsOneWidget);
  });

  testWidgets('情绪六轴全部上屏，数值就是库里的原值', (tester) async {
    final snap = StatusSnapshot(
      facts: 4,
      raws: 296,
      links: 3,
      archived: 0,
      rawsLastDay: 2,
      sessions: 1,
      plugins: 79,
      dbBytes: 1024,
      backupCount: 1,
      backupBytes: 2048,
      sources: const [],
      metrics: const [MetricReading(label: '记忆', hint: '测试', value: '4 件')],
      emotion: EmotionReading(
        label: '平静',
        pleasure: 0.5,
        arousal: 0.45,
        dominance: 0.5,
        mood: 0.476,
        energy: 56,
        tension: 0.072,
        at: DateTime(2026, 12, 2, 13, 11),
      ),
    );

    await tester.pumpWidget(host(snap));
    await tester.pumpAndSettle();

    // 界面文字都经 `design/text_i18n.dart` 的 `Text` 垫片，`find.text`
    // 认的是那一层之上的 `RichText`，所以一律用 `textContaining`。
    // 面板标题与副标题：一条 meta 说完「哪一种情绪、什么时候」。
    expect(find.textContaining('此刻情绪'), findsOneWidget);
    expect(find.textContaining('平静 · 13:11'), findsOneWidget);

    // 六条轴的标签都在，一条都不能少。
    for (final label in ['愉悦', '唤醒', '支配', '心情', '精力', '紧张']) {
      expect(find.textContaining(label), findsWidgets, reason: '缺了「$label」这条轴');
    }

    // 数值照库里的原值显示。0.5 就是中性，不能再套一层映射画成 0.75；
    // 精力是 0–100 的量纲，也不能显示成 0.56。
    expect(find.textContaining('0.50'), findsWidgets);
    expect(find.textContaining('0.45'), findsOneWidget);
    expect(find.textContaining('0.48'), findsOneWidget);
    expect(find.textContaining('56'), findsWidgets);
    expect(find.textContaining('0.07'), findsOneWidget);
  });

  testWidgets('六维情绪图把当前读数收成一张雷达图', (tester) async {
    relationshipLoader = () async => null;

    StatusSnapshot snapOf(EmotionReading emotion) => StatusSnapshot(
      facts: 4,
      raws: 296,
      links: 3,
      archived: 0,
      rawsLastDay: 2,
      sessions: 1,
      plugins: 79,
      dbBytes: 1024,
      backupCount: 1,
      backupBytes: 2048,
      sources: const [],
      metrics: const [MetricReading(label: '记忆', hint: '测试', value: '4 件')],
      emotion: emotion,
    );

    // A/B 两组读数：六个轴互不相同，两组之间也不共用任何数字。只有这样
    // 才看得出图上每个顶点摆的是哪条轴，以及切换后旧值有没有留在屏幕上。
    final a = EmotionReading(
      label: '兴奋',
      pleasure: 0.61,
      arousal: 0.51,
      dominance: 0.41,
      mood: 0.11,
      energy: 21,
      tension: 0.31,
      at: DateTime(2026, 12, 2, 13, 11),
    );
    final b = EmotionReading(
      label: '低落',
      pleasure: 0.39,
      arousal: 0.49,
      dominance: 0.59,
      mood: 0.89,
      energy: 79,
      tension: 0.69,
      at: DateTime(2026, 12, 2, 13, 11),
    );

    // 只看图这一棵子树，免得和下面同名的横条轴标签混淆。
    Finder onChart(String text) => find.descendant(
      of: find.byType(DesktopEmotionChart),
      matching: find.textContaining(text),
    );

    const axisLabels = ['心情', '精力', '紧张', '支配', '唤醒', '愉悦'];

    await tester.pumpWidget(host(snapOf(a)));
    await tester.pumpAndSettle();

    // 轴名就是下面 `_Axis` 的原读数轴名与官方译文（支配 / 唤醒…），
    // 图上不再另起「掌控感」「激动」那一套叫法。
    for (final label in axisLabels) {
      expect(onChart(label), findsWidgets, reason: '缺了雷达图上的「$label」');
    }
    expect(onChart('掌控感'), findsNothing);
    expect(onChart('激动'), findsNothing);
    // 「掌控感」这一套名字连整个面板都不该再有（「激动」是横条 唤醒 的右端
    // 端点名，属于官方原文，不在图里出现即可）。
    expect(find.textContaining('掌控感'), findsNothing);

    // 顶点摆法：左列自上而下 心情 / 精力 / 紧张，右列自上而下 愉悦 / 唤醒 / 支配，
    // 与 `_EmotionPlot` 的顶点顺序（左上、左中、左下、右下、右中、右上）一致。
    final midX = tester.getCenter(find.byType(DesktopEmotionChart)).dx;
    double top(String t) => tester.getCenter(onChart(t).first).dy;
    double left(String t) => tester.getCenter(onChart(t).first).dx;
    expect(top('心情'), lessThan(top('精力')));
    expect(top('精力'), lessThan(top('紧张')));
    expect(top('愉悦'), lessThan(top('唤醒')));
    expect(top('唤醒'), lessThan(top('支配')));
    expect(left('心情'), lessThan(midX));
    expect(left('愉悦'), greaterThan(midX));

    // 图上的数字是该轴的百分比，同一条轴的原值仍由横条给：两者同源。
    for (final pct in ['11%', '21%', '31%', '41%', '51%', '61%']) {
      expect(onChart(pct), findsOneWidget, reason: '雷达图少了 $pct');
    }
    for (final raw in ['0.11', '0.31', '0.41', '0.51', '0.61']) {
      expect(find.textContaining(raw), findsOneWidget);
    }

    // 切到 B：同一张图换成另一组读数，A 的数字一个都不能留在屏幕上。
    await tester.pumpWidget(host(snapOf(b)));
    await tester.pumpAndSettle();
    for (final pct in ['89%', '79%', '69%', '59%', '49%', '39%']) {
      expect(onChart(pct), findsOneWidget);
    }
    for (final gone in [
      '11%',
      '21%',
      '31%',
      '41%',
      '51%',
      '61',
      '0.11',
      '0.31',
      '0.41',
      '0.51',
      '0.61',
    ]) {
      expect(
        find.textContaining(gone),
        findsNothing,
        reason: 'A 的 $gone 留在了屏幕上',
      );
    }

    // 窄版（右栏常驻 280）也要有这张图，轴名与百分比仍在。
    await tester.pumpWidget(host(snapOf(a), narrow: true));
    await tester.pumpAndSettle();
    for (final label in axisLabels) {
      expect(onChart(label), findsWidgets);
    }
    expect(onChart('61%'), findsOneWidget);

    // 空值：还没有第一份情绪读数时，面板保持官方的「还没有落定」，
    // 不画一张空图，也不冒出图上的轴名。
    await tester.pumpWidget(host(StatusSnapshot.empty));
    await tester.pumpAndSettle();
    expect(find.textContaining('情绪还没有第一次落定'), findsOneWidget);
    expect(find.byType(DesktopEmotionChart), findsNothing);
  });
}
