import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/design/theme.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/relationship_reading.dart';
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

    // 宽版与窄版（右栏常驻 280）都要有这张图。
    for (final narrow in [false, true]) {
      await tester.pumpWidget(host(snap, narrow: narrow));
      await tester.pumpAndSettle();

      // 图上的轴名。「掌控感」「激动」对应六轴读数里的「支配」「唤醒」，
      // 图不改读数，只是换一组更贴近当下的名字摆在六个顶点上。
      for (final label in ['掌控感', '激动', '心情', '精力', '紧张', '愉悦']) {
        expect(
          find.textContaining(label),
          findsWidgets,
          reason: '缺了雷达图上的「$label」',
        );
      }
      // 图上的比例是百分比，六轴读数里则是原值小数，两者都要在场。
      expect(find.textContaining('48%'), findsOneWidget);
      expect(find.textContaining('45%'), findsOneWidget);
      expect(find.textContaining('56%'), findsOneWidget);
      expect(find.textContaining('0.48'), findsOneWidget);
    }

    // 空值：还没有第一份情绪读数时，面板保持官方的「还没有落定」，
    // 不画一张空图，也不冒出图上的轴名。
    await tester.pumpWidget(host(StatusSnapshot.empty));
    await tester.pumpAndSettle();
    expect(find.textContaining('情绪还没有第一次落定'), findsOneWidget);
    expect(find.textContaining('掌控感'), findsNothing);
  });
}
