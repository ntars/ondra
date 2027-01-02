import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ondra/design/dialog.dart';
import 'package:ondra/design/theme.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/contracts/memory_current.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_stub.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_chain.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_event_model.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_history.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_injection.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_injection_model.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_injection_source_io.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_page.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_types.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/persona_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-status/ui/status_types.dart';

import 'support/form_factor.dart';

const _log = '''
2026-12-11 09:20:03 INFO [ondra.prompt-inject] inject.budget=1200 entries=1 chars=210 dropped=0 over=yes
2026-12-11 09:20:03 INFO [ondra.prompt-inject] inject.seg id=anniversary items=1 chars=210 dropped=0 core=no
2026-12-11 09:20:03 INFO [ondra.prompt-inject] inject.src id=mem:f3 block=anniversary lib=memory_fact by=user chars=70
2026-12-11 09:30:05 INFO [ondra.prompt-inject] inject.budget=2048 entries=2 chars=520 dropped=1 over=no
2026-12-11 09:30:05 INFO [ondra.prompt-inject] inject.seg id=pinned items=1 chars=160 dropped=0 core=yes
2026-12-11 09:30:05 INFO [ondra.prompt-inject] inject.seg id=recall items=1 chars=280 dropped=1 core=no
2026-12-11 09:30:05 INFO [ondra.prompt-inject] inject.drop id=mem:f2 block=recall chars=120 reason=over-budget
2026-12-11 09:30:05 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=recall lib=memory_fact by=model chars=88
2026-12-11 09:30:05 INFO [ondra.prompt-inject] inject.src id=promise:p1 block=promises lib=- by=- chars=32
2026-12-11 09:30:05 INFO [ondra.persona-assemble] unrelated log line
''';

const _visibleSnapshot = MemorySnapshot(
  facts: [
    MemoryRecord(
      id: 'f1',
      category: 'event',
      text: '外婆的生日改到周六在宁波过。',
      salience: 90,
      createdAt: null,
      hits: 7,
    ),
    MemoryRecord(
      id: 'f2',
      category: 'event',
      text: '周五原定回宁波给外婆过生日。',
      salience: 75,
      createdAt: null,
    ),
    MemoryRecord(
      id: 'f3',
      category: 'person',
      text: '外婆住在宁波。',
      salience: 60,
      createdAt: null,
    ),
  ],
  links: [],
);

const _attributedLog = '''
2026-12-12 10:00:01 INFO [ondra.prompt-inject] inject.budget=900 entries=2 chars=300 dropped=1 over=no session=ondra-1 persona=p1
2026-12-12 10:00:01 INFO [ondra.prompt-inject] inject.seg id=pinned items=1 chars=160 dropped=0 core=yes
2026-12-12 10:00:01 INFO [ondra.prompt-inject] inject.seg id=recall items=1 chars=280 dropped=1 core=no
2026-12-12 10:00:01 INFO [ondra.prompt-inject] inject.drop id=mem:f2 block=recall chars=120 reason=over-budget
2026-12-12 10:00:01 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=recall lib=memory_fact by=model chars=88
2026-12-12 10:00:02 INFO [ondra.prompt-inject] inject.budget=900 entries=1 chars=55 dropped=0 over=no session=ondra-2 persona=p1
2026-12-12 10:00:02 INFO [ondra.prompt-inject] inject.src id=mem:f3 block=recall lib=memory_fact by=model chars=45
2026-12-12 10:00:03 INFO [ondra.prompt-inject] inject.budget=900 entries=1 chars=55 dropped=0 over=no session=ondra-1 persona=p2
2026-12-12 10:00:03 INFO [ondra.prompt-inject] inject.src id=mem:f4 block=recall lib=memory_fact by=model chars=45
2026-12-12 10:00:04 INFO [ondra.prompt-inject] inject.budget=900 entries=1 chars=55 dropped=0 over=no session=- persona=-
2026-12-12 10:00:04 INFO [ondra.prompt-inject] inject.src id=mem:f5 block=recall lib=memory_fact by=model chars=45
''';

const _legacyLog = '''
2026-12-12 09:59:59 INFO [ondra.prompt-inject] inject.budget=500 entries=1 chars=20 dropped=0 over=no
2026-12-12 09:59:59 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=pinned lib=memory_fact by=user chars=20
''';

const _scoredLog = '''
2026-12-13 11:00:01 INFO [ondra.prompt-inject] inject.budget=900 entries=1 chars=55 dropped=0 over=no session=ondra-1 persona=p1
2026-12-13 11:00:01 INFO [ondra.prompt-inject] inject.src id=mem:f3 block=pinned lib=memory_fact by=user chars=45 weight=1100 via=- score=-
2026-12-13 11:00:05 INFO [ondra.prompt-inject] inject.budget=900 entries=2 chars=300 dropped=1 over=no session=ondra-1 persona=p1
2026-12-13 11:00:05 INFO [ondra.prompt-inject] inject.seg id=recall items=1 chars=88 dropped=1 core=no
2026-12-13 11:00:05 INFO [ondra.prompt-inject] inject.drop id=mem:f2 block=recall chars=120 reason=over-budget weight=499 via=bigram score=0.016
2026-12-13 11:00:05 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=recall lib=memory_fact by=model chars=88 weight=500 via=bigram:graph score=0.032787
''';

const _detailLog = '''
2026-12-14 10:00:00 INFO [ondra.prompt-inject] inject.budget=900 entries=1 chars=55 dropped=1 over=no session=ondra-1 persona=p1
2026-12-14 10:00:00 INFO [ondra.prompt-inject] inject.drop id=mem:f2 block=recall chars=40 reason=over-budget weight=499 via=bigram score=0.016 paths=bigram:2:-:- fac=0.1,-,-,-,- inject=0.002 ifac=1,0.016,1,1,1,1
2026-12-14 10:00:00 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=recall lib=memory_fact by=model chars=40 weight=500 via=bigram:graph score=0.045 paths=bigram:1:5.5:0.016393|graph:2:0.75:0.016129 fac=-,0.5,0.25,0.8,0.9 inject=0.012346 ifac=0.4,0.045,1,0.3,1.3,1.5
''';

const _attributionSnapshot = MemorySnapshot(
  facts: [
    MemoryRecord(
      id: 'f1',
      category: 'event',
      text: '外婆的生日改到周六在宁波过。',
      salience: 90,
      createdAt: null,
    ),
    MemoryRecord(
      id: 'f2',
      category: 'event',
      text: '周五原定回宁波给外婆过生日。',
      salience: 75,
      createdAt: null,
    ),
    MemoryRecord(
      id: 'f3',
      category: 'person',
      text: '只有另一个会话选入的事实。',
      salience: 70,
      createdAt: null,
    ),
    MemoryRecord(
      id: 'f4',
      category: 'person',
      text: '只有另一个角色选入的事实。',
      salience: 65,
      createdAt: null,
    ),
    MemoryRecord(
      id: 'f5',
      category: 'person',
      text: '只有缺少归属标识的轮次选入的事实。',
      salience: 60,
      createdAt: null,
    ),
  ],
  links: [],
);

void main() {
  group('召回时间线数据层', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('ondra-injection-');
    });

    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('解析本机日志：多轮按时间倒序，预算/分段/选入/未装入字段齐全', () async {
      final path = '${tmp.path}/ondra-code.log';
      await File(path).writeAsString(_log);
      final timeline = await loadMemoryInjectionLog(logPath: path);
      expect(timeline.note, isNull);
      expect(timeline.turns, hasLength(2));
      expect(timeline.turns.first.at, DateTime(2026, 12, 11, 9, 30, 5));
      expect(timeline.turns.last.at, DateTime(2026, 12, 11, 9, 20, 3));

      final latest = timeline.turns.first;
      expect(latest.budgetChars, 2048);
      expect(latest.usedChars, 520);
      expect(latest.entries, 2);
      expect(latest.dropped, 1);
      expect(latest.overBudget, isFalse);
      expect(latest.segments.map((s) => s.id), ['pinned', 'recall']);
      expect(latest.segments.first.core, isTrue);
      expect(latest.sources, hasLength(2));
      expect(latest.sources.first.id, 'mem:f1');
      expect(latest.sources.first.factId, 'f1');
      expect(latest.sources.first.block, 'recall');
      expect(latest.sources.first.lib, 'memory_fact');
      expect(latest.sources.first.by, 'model');
      expect(latest.sources.first.chars, 88);
      expect(latest.sources.last.factId, isNull, reason: 'promise 不是记忆事实');
      expect(latest.drops.single.factId, 'f2');
      expect(latest.drops.single.reason, 'over-budget');

      final older = timeline.turns.last;
      expect(older.budgetChars, 1200);
      expect(older.overBudget, isTrue);
      expect(older.sources.single.factId, 'f3');
      expect(older.drops, isEmpty);
    });

    test('缺失、空文件、无注入记录与坏行都给出真实原因，不伪造轮次', () async {
      final missing = await loadMemoryInjectionLog(
        logPath: '${tmp.path}/does-not-exist.log',
      );
      expect(missing.turns, isEmpty);
      expect(missing.note, contains('还没有本机插件日志'));

      final emptyPath = '${tmp.path}/empty.log';
      await File(emptyPath).writeAsString('');
      final empty = await loadMemoryInjectionLog(logPath: emptyPath);
      expect(empty.turns, isEmpty);
      expect(empty.note, contains('日志还是空的'));

      final unrelatedPath = '${tmp.path}/unrelated.log';
      await File(unrelatedPath).writeAsString(
        '2026-12-11 09:00:00 INFO [ondra.persona-assemble] hello\n',
      );
      final unrelated = await loadMemoryInjectionLog(logPath: unrelatedPath);
      expect(unrelated.turns, isEmpty);
      expect(unrelated.note, contains('还没有记忆注入记录'));

      final badPath = '${tmp.path}/bad.log';
      await File(badPath).writeAsString(
        '2026-12-11 09:00:00 INFO [ondra.prompt-inject] inject.src id=mem:orphan block=pinned lib=memory_fact by=user chars=20\n'
        '2026-12-11 09:00:01 INFO [ondra.prompt-inject] inject.budget=not-a-number entries=1 chars=10 dropped=0 over=no\n'
        '2026-12-11 09:00:02 INFO [ondra.prompt-inject] inject.budget=800 entries=1 chars=90 dropped=0 over=no\n'
        '2026-12-11 09:00:02 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=recall lib=memory_fact by=user chars=40\n',
      );
      final bad = await loadMemoryInjectionLog(logPath: badPath);
      expect(bad.turns, hasLength(1));
      expect(bad.turns.single.sources.single.factId, 'f1');
      expect(bad.note, contains('无法解析'));
      expect(bad.note, contains('没有对应的预算行'));
    });

    test('坏预算行先收口上一轮，后续明细不会并进旧轮', () {
      final parsed = parseInjectionLogLines(
        '''
2026-12-11 10:00:00 INFO [ondra.prompt-inject] inject.budget=800 entries=1 chars=50 dropped=0 over=no
2026-12-11 10:00:00 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=recall lib=memory_fact by=user chars=40
2026-12-11 10:00:05 INFO [ondra.prompt-inject] inject.budget=bad entries=1 chars=50 dropped=0 over=no
2026-12-11 10:00:05 INFO [ondra.prompt-inject] inject.src id=mem:f2 block=recall lib=memory_fact by=user chars=40
2026-12-11 10:00:10 INFO [ondra.prompt-inject] inject.budget=800 entries=1 chars=50 dropped=0 over=no
2026-12-11 10:00:10 INFO [ondra.prompt-inject] inject.src id=mem:f3 block=recall lib=memory_fact by=user chars=40
'''
            .split('\n'),
      );
      expect(parsed.turns, hasLength(2));
      expect(parsed.turns.first.sources.single.factId, 'f3');
      expect(parsed.turns.last.sources.map((e) => e.factId), [
        'f1',
      ], reason: '坏预算行之后的 mem:f2 不能并进上一轮');
      expect(parsed.note, contains('无法解析'));
      expect(parsed.note, contains('没有对应的预算行'));
    });

    test('日志超过读取上限时标出 truncated（即使轮数不足 50）', () async {
      final path = '${tmp.path}/large.log';
      final pad =
          '2026-12-11 09:00:00 INFO [ondra.other] '
          '${'x' * 1000}\n';
      final buffer = StringBuffer();
      for (var i = 0; i < 600; i++) {
        buffer.write(pad);
      }
      buffer.write(
        '2026-12-11 10:00:00 INFO [ondra.prompt-inject] inject.budget=800 entries=1 chars=50 dropped=0 over=no\n',
      );
      buffer.write(
        '2026-12-11 10:00:00 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=recall lib=memory_fact by=user chars=40\n',
      );
      await File(path).writeAsString(buffer.toString());
      final timeline = await loadMemoryInjectionLog(logPath: path);
      expect(timeline.turns, hasLength(1));
      expect(timeline.turns.single.sources.single.factId, 'f1');
      expect(timeline.truncated, isTrue, reason: '超过 512KB 只读尾部必须标注');
    });

    test('按当前星图过滤：只展开可见事实，其他角色/缺失事实只计数', () {
      final raw = parseInjectionLogLines(_log.split('\n'));
      const snapshot = MemorySnapshot(
        facts: [
          MemoryRecord(
            id: 'f1',
            category: 'event',
            text: '外婆的生日改到周六在宁波过。',
            salience: 90,
            createdAt: null,
          ),
          MemoryRecord(
            id: 'f2',
            category: 'event',
            text: '周五原定回宁波给外婆过生日。',
            salience: 75,
            createdAt: null,
          ),
        ],
        links: [],
      );
      final view = projectInjectionTimeline(raw, snapshot);
      expect(view.turns, hasLength(1));
      expect(view.hiddenTurns, 1, reason: '第二轮只对应 f3，当前星图不可见');
      expect(view.turns.single.selected.single.fact.id, 'f1');
      expect(view.turns.single.dropped.single.fact.id, 'f2');
      expect(view.turns.single.hiddenSelected, 1, reason: 'promise 不展开');
      expect(view.turns.single.hiddenDropped, 0);
      expect(view.hiddenItems, 1);
      expect(injectionBlockLabel('recall'), '这会儿想起来的');
      expect(injectionDropReasonLabel('over-budget'), '超出注入预算');
      expect(injectionLibLabel('memory_fact'), '记忆事实');
      expect(injectionByLabel('model'), '角色');
    });
    test('解析新格式预算行的 session/persona 字段，缺失值保持可区分', () {
      final timeline = parseInjectionLogLines(
        '$_legacyLog\n$_attributedLog'.split('\n'),
      );
      expect(timeline.turns, hasLength(5));
      final tagged = timeline.turns.firstWhere(
        (t) => t.at == DateTime(2026, 12, 12, 10, 0, 1),
      );
      expect(tagged.hasAttributionFields, isTrue);
      expect(tagged.sessionId, 'ondra-1');
      expect(tagged.personaId, 'p1');
      final missing = timeline.turns.firstWhere(
        (t) => t.at == DateTime(2026, 12, 12, 10, 0, 4),
      );
      expect(missing.hasAttributionFields, isTrue);
      expect(missing.sessionId, isNull, reason: '- 表示内核当时没取到标识');
      expect(missing.personaId, isNull);
      final legacy = timeline.turns.firstWhere(
        (t) => t.at == DateTime(2026, 12, 12, 9, 59, 59),
      );
      expect(legacy.hasAttributionFields, isFalse);
      expect(legacy.attributed, isFalse);
      expect(tagged.attributed, isTrue);
    });

    test('新格式按角色/会话严格过滤，旧格式退回可见记忆降级并明确区分', () {
      final raw = parseInjectionLogLines(
        '$_legacyLog\n$_attributedLog'.split('\n'),
      );
      final view = projectInjectionTimeline(
        raw,
        _attributionSnapshot,
        personaId: 'p1',
        sessionId: 'ondra-1',
      );
      expect(view.turns, hasLength(2), reason: '只剩当前会话新格式 + 旧格式');
      expect(view.turns.first.turn.sessionId, 'ondra-1');
      expect(view.turns.first.turn.personaId, 'p1');
      expect(view.turns.first.turn.hasAttributionFields, isTrue);
      expect(view.turns.first.selected.single.fact.id, 'f1');
      expect(view.turns.first.dropped.single.fact.id, 'f2');
      expect(view.turns.last.turn.hasAttributionFields, isFalse);
      expect(view.turns.last.selected.single.fact.id, 'f1');
      expect(view.legacyTurns, 1);
      expect(view.hiddenOtherSession, 1);
      expect(view.hiddenOtherPersona, 1);
      expect(view.unattributedTurns, 1);
      expect(view.hiddenTurns, 0);
      expect(view.sessionUnfiltered, isFalse);

      final noSession = projectInjectionTimeline(
        raw,
        _attributionSnapshot,
        personaId: 'p1',
      );
      expect(noSession.sessionUnfiltered, isTrue);
      expect(noSession.hiddenOtherSession, 0);
      expect(noSession.hiddenOtherPersona, 1);
      expect(noSession.turns, hasLength(3), reason: '同角色两个会话 + 旧格式都保留');
    });

    test('解析逐条权重与召回路径：新格式可取、旧日志保持缺失', () {
      final scored = parseInjectionLogLines(_scoredLog.split('\n'));
      expect(scored.turns, hasLength(2));
      final latest = scored.turns.first;
      final src = latest.sources.single;
      expect(src.factId, 'f1');
      expect(src.weight, 500);
      expect(src.score, closeTo(0.032787, 1e-9));
      expect(src.via, ['bigram', 'graph']);
      expect(src.hasScoringFields, isTrue);
      expect(src.scoringLabel, '权重 500 · 召回路径 bigram → graph · 融合分 0.032787');
      final drop = latest.drops.single;
      expect(drop.factId, 'f2');
      expect(drop.weight, 499);
      expect(drop.score, closeTo(0.016, 1e-9));
      expect(drop.via, ['bigram']);
      expect(drop.hasScoringFields, isTrue);
      expect(drop.scoringLabel, '权重 499 · 召回路径 bigram · 融合分 0.016');

      final nonRecall = scored.turns.last.sources.single;
      expect(nonRecall.block, 'pinned');
      expect(nonRecall.weight, 1100);
      expect(nonRecall.score, isNull);
      expect(nonRecall.via, isNull);
      expect(nonRecall.hasScoringFields, isTrue);
      expect(nonRecall.scoringLabel, '权重 1100 · 无召回路径');

      final legacy = parseInjectionLogLines(_legacyLog.split('\n'));
      final oldSrc = legacy.turns.single.sources.single;
      expect(oldSrc.weight, isNull);
      expect(oldSrc.score, isNull);
      expect(oldSrc.via, isNull);
      expect(oldSrc.hasScoringFields, isFalse);
      expect(oldSrc.scoringLabel, '旧日志没有逐条打分');
      expect(injectionNumberLabel(500), '500');
      expect(injectionNumberLabel(0.032787), '0.032787');
      expect(injectionNumberLabel(null), '未记录');
    });

    test('坏数字按缺失处理，不伪造权重或融合分', () {
      final parsed = parseInjectionLogLines(
        '''
2026-12-13 12:00:00 INFO [ondra.prompt-inject] inject.budget=800 entries=1 chars=90 dropped=1 over=no session=ondra-1 persona=p1
2026-12-13 12:00:00 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=recall lib=memory_fact by=model chars=40 weight=abc via=bigram: score=NaN
2026-12-13 12:00:00 INFO [ondra.prompt-inject] inject.drop id=mem:f2 block=recall chars=40 reason=over-budget weight=- via=- score=Infinity
'''
            .split('\n'),
      );
      final turn = parsed.turns.single;
      final src = turn.sources.single;
      expect(src.weight, isNull);
      expect(src.score, isNull);
      expect(src.via, ['bigram'], reason: '空通道被忽略，保留可解析通道');
      expect(src.hasScoringFields, isTrue);
      expect(src.scoringLabel, '权重缺失 · 召回路径 bigram · 融合分未记录');
      final drop = turn.drops.single;
      expect(drop.weight, isNull);
      expect(drop.score, isNull);
      expect(drop.via, isNull);
      expect(drop.hasScoringFields, isTrue);
      expect(drop.scoringLabel, '旧日志没有逐条打分');
      expect(parsed.note, isNull, reason: '坏可选字段不算坏行');
    });
    test('解析逐通道路径与五/六因子：新格式可取、旧日志保持缺失', () {
      final timeline = parseInjectionLogLines(_detailLog.split('\n'));
      final turn = timeline.turns.single;
      final src = turn.sources.single;
      expect(src.paths, hasLength(2));
      expect(src.paths![0].channel, 'bigram');
      expect(src.paths![0].rank, 1);
      expect(src.paths![0].raw, 5.5);
      expect(src.paths![0].rrf, closeTo(0.016393, 1e-9));
      expect(src.paths![1].channel, 'graph');
      expect(src.paths![1].rank, 2);
      expect(src.paths![1].raw, 0.75);
      expect(src.paths![1].rrf, closeTo(0.016129, 1e-9));
      expect(src.factors, isNotNull);
      expect(src.factors!.semantic, isNull);
      expect(src.factors!.keyword, 0.5);
      expect(src.factors!.graph, 0.25);
      expect(src.factors!.importance, 0.8);
      expect(src.factors!.freshness, 0.9);
      expect(src.inject, closeTo(0.012346, 1e-9));
      expect(src.injectFactors, isNotNull);
      expect(src.injectFactors!.wLayer, 0.4);
      expect(src.injectFactors!.matchPath, 0.045);
      expect(src.injectFactors!.decayShort, 1);
      expect(src.injectFactors!.cooldown, 0.3);
      expect(src.injectFactors!.mood, 1.3);
      expect(src.injectFactors!.ctx, 1.5);
      expect(src.hasPathDetailFields, isTrue);
      expect(
        src.pathDetailLabel,
        '路径 bigram #1 raw 5.5 rrf 0.016393 | graph #2 raw 0.75 rrf 0.016129'
        ' · 五因子 语义 未记录 · 关键词 0.5 · 图谱 0.25 · 重要 0.8 · 新鲜 0.9'
        ' · 融合分 0.045 · 注入分 0.012346'
        ' · 六因子 层级 0.4 · 匹配 0.045 · 衰减 1 · 冷却 0.3 · 情绪 1.3 · 语境 1.5',
      );

      final drop = turn.drops.single;
      expect(drop.paths, hasLength(1));
      expect(drop.paths!.single.channel, 'bigram');
      expect(drop.paths!.single.rank, 2);
      expect(drop.paths!.single.raw, isNull);
      expect(drop.paths!.single.rrf, isNull);
      expect(drop.factors!.semantic, 0.1);
      expect(drop.factors!.keyword, isNull);
      expect(drop.inject, closeTo(0.002, 1e-9));
      expect(drop.injectFactors!.ctx, 1);
      expect(drop.hasPathDetailFields, isTrue);
      expect(
        drop.pathDetailLabel,
        startsWith('路径 bigram #2 raw 未记录 rrf 未记录 · 五因子 语义 0.1'),
      );
    });

    test('旧日志与全缺失明细明确标注，不伪造路径或因子', () {
      final legacy = parseInjectionLogLines(_legacyLog.split('\n'));
      final oldSrc = legacy.turns.single.sources.single;
      expect(oldSrc.paths, isNull);
      expect(oldSrc.factors, isNull);
      expect(oldSrc.inject, isNull);
      expect(oldSrc.injectFactors, isNull);
      expect(oldSrc.hasPathDetailFields, isFalse);
      expect(oldSrc.pathDetailLabel, '旧日志没有逐条打分/路径明细');

      final scored = parseInjectionLogLines(_scoredLog.split('\n'));
      final scoredSrc = scored.turns.first.sources.single;
      expect(scoredSrc.hasScoringFields, isTrue);
      expect(scoredSrc.hasPathDetailFields, isFalse);
      expect(scoredSrc.pathDetailLabel, '旧日志没有逐条打分/路径明细');

      final emptyDetail = parseInjectionLogLines(
        '''
2026-12-14 11:00:00 INFO [ondra.prompt-inject] inject.budget=900 entries=1 chars=55 dropped=0 over=no session=ondra-1 persona=p1
2026-12-14 11:00:00 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=pinned lib=memory_fact by=user chars=45 weight=1100 via=- score=- paths=- fac=-,-,-,-,- inject=- ifac=-,-,-,-,-,-
'''
            .split('\n'),
      );
      final pinned = emptyDetail.turns.single.sources.single;
      expect(pinned.hasPathDetailFields, isTrue);
      expect(pinned.paths, isNull);
      expect(pinned.factors, isNull);
      expect(pinned.inject, isNull);
      expect(pinned.injectFactors, isNull);
      expect(pinned.pathDetailLabel, '旧日志没有逐条打分/路径明细');
    });

    test('路径与因子坏值按缺失处理，通道去重且最多 8 条', () {
      final parsed = parseInjectionLogLines(
        '''
2026-12-14 12:00:00 INFO [ondra.prompt-inject] inject.budget=800 entries=1 chars=90 dropped=0 over=no session=ondra-1 persona=p1
2026-12-14 12:00:00 INFO [ondra.prompt-inject] inject.src id=mem:f1 block=recall lib=memory_fact by=model chars=40 weight=500 via=bigram score=0.045 paths=bigram:abc:NaN:-|graph:1:2|:1:2:3|bigram:9:9:9|ch3:3:3:3|ch4:4:4:4|ch5:5:5:5|ch6:6:6:6|ch7:7:7:7|ch8:8:8:8|ch9:9:9:9 fac=0.1,NaN,abc,- inject=Infinity ifac=0.4,abc,Infinity
'''
            .split('\n'),
      );
      final src = parsed.turns.single.sources.single;
      expect(src.paths, hasLength(8), reason: '坏通道跳过、同名通道去重、最多 8 条');
      expect(src.paths!.map((p) => p.channel), [
        'bigram',
        'graph',
        'ch3',
        'ch4',
        'ch5',
        'ch6',
        'ch7',
        'ch8',
      ]);
      expect(src.paths!.first.rank, isNull);
      expect(src.paths!.first.raw, isNull);
      expect(src.paths!.first.rrf, isNull);
      expect(src.paths![1].rank, 1);
      expect(src.paths![1].raw, 2);
      expect(src.paths![1].rrf, isNull);
      expect(src.factors, isNotNull);
      expect(src.factors!.semantic, 0.1);
      expect(src.factors!.keyword, isNull);
      expect(src.factors!.graph, isNull);
      expect(src.factors!.importance, isNull);
      expect(src.factors!.freshness, isNull);
      expect(src.inject, isNull);
      expect(src.injectFactors, isNotNull);
      expect(src.injectFactors!.wLayer, 0.4);
      expect(src.injectFactors!.matchPath, isNull);
      expect(src.injectFactors!.decayShort, isNull);
      expect(src.injectFactors!.cooldown, isNull);
      expect(src.hasPathDetailFields, isTrue);
      expect(parsed.note, isNull, reason: '坏可选字段不算坏行');
    });
  });

  group('召回时间线界面', () {
    final originalSnapshot = memorySnapshotLoader;
    final originalHistory = memoryHistoryLoader;
    final originalRevisions = memoryRevisions;
    final originalInjection = memoryInjectionLoader;
    final originalEvents = memoryEventLoader;

    tearDown(() {
      memorySnapshotLoader = originalSnapshot;
      memoryHistoryLoader = originalHistory;
      memoryRevisions = originalRevisions;
      memoryInjectionLoader = originalInjection;
      memoryEventLoader = originalEvents;
    });

    Future<void> pumpPage(WidgetTester tester) async {
      memorySnapshotLoader = () async => _visibleSnapshot;
      memoryHistoryLoader = (_) async => const [];
      memoryRevisions = () => const Stream<StatusRevision>.empty();
      memoryEventLoader =
          ({
            required List<String> visibleIds,
            String? personaId,
            String? dbPath,
            bool? eventAnnotationsEnabled,
          }) async => const MemoryEventSnapshot.empty(
            annotationsNote:
                '事件标注实验开关 event-annotations 关闭：只显示主事件成员与阶段，不读取可选标注。',
          );
      tester.view.physicalSize = const Size(960, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ondraTheme(Brightness.light),
          home: const Material(child: MemoryPage()),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('召回时间线'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Finder inDialog(Finder matching) => find.descendant(
      of: find.byType(MemoryInjectionDialog),
      matching: matching,
    );

    Future<void> pumpDialog(
      WidgetTester tester, {
      required MemorySnapshot snapshot,
      required MemoryInjectionTimeline timeline,
      MemoryInjectionLoader? loader,
      String? persona,
      String? sessionId,
    }) async {
      tester.view.physicalSize = const Size(960, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ondraTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => OndraDialog.show<void>(
                    context,
                    MemoryInjectionDialog(
                      snapshot: snapshot,
                      persona: persona,
                      sessionId: sessionId,
                      loader: loader ?? () async => timeline,
                    ),
                  ),
                  child: const Text('打开时间线'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开时间线'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('新格式按当前角色/会话严格归属，旧格式明确标注并隐藏其他角色与会话', (tester) async {
      await pumpDialog(
        tester,
        snapshot: _attributionSnapshot,
        timeline: parseInjectionLogLines(
          '$_legacyLog\n$_attributedLog'.split('\n'),
        ),
        persona: 'p1',
        sessionId: 'ondra-1',
      );
      expect(find.byType(MemoryInjectionDialog), findsOneWidget);
      expect(
        inDialog(find.textContaining('会话 ondra-1 · 角色 p1')),
        findsOneWidget,
      );
      expect(
        inDialog(find.textContaining('旧格式（无角色/会话字段，按可见记忆过滤）')),
        findsOneWidget,
      );
      expect(inDialog(find.text('外婆的生日改到周六在宁波过。')), findsWidgets);
      expect(inDialog(find.text('周五原定回宁波给外婆过生日。')), findsOneWidget);
      expect(inDialog(find.text('只有另一个会话选入的事实。')), findsNothing);
      expect(inDialog(find.text('只有另一个角色选入的事实。')), findsNothing);
      expect(inDialog(find.text('只有缺少归属标识的轮次选入的事实。')), findsNothing);
      expect(inDialog(find.textContaining('其中 1 轮来自旧格式日志')), findsOneWidget);
      expect(inDialog(find.textContaining('已隐藏 1 轮属于其他角色')), findsOneWidget);
      expect(inDialog(find.textContaining('已隐藏 1 轮属于同角色其他会话')), findsOneWidget);
      expect(
        inDialog(find.textContaining('有 1 轮写了 session/persona 但值缺失')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('旧格式隐藏轮次只提示一次，说明文案不再声称日志没有角色编号', (tester) async {
      await pumpDialog(
        tester,
        snapshot: _attributionSnapshot,
        timeline: parseInjectionLogLines(
          '''
2026-12-12 09:00:00 INFO [ondra.prompt-inject] inject.budget=300 entries=1 chars=20 dropped=0 over=no
2026-12-12 09:00:00 INFO [ondra.prompt-inject] inject.src id=mem:not-visible block=recall lib=memory_fact by=user chars=20
$_attributedLog'''
              .split('\n'),
        ),
        persona: 'p1',
        sessionId: 'ondra-1',
      );
      expect(inDialog(find.textContaining('已隐藏 1 轮')), findsOneWidget);
      expect(inDialog(find.textContaining('日志不含角色编号')), findsNothing);
      expect(
        inDialog(find.textContaining('新格式日志按当前角色与会话严格归属')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('当前会话未知时只按角色过滤并明确提示未按会话收窄', (tester) async {
      await pumpDialog(
        tester,
        snapshot: _attributionSnapshot,
        timeline: parseInjectionLogLines(
          '$_legacyLog\n$_attributedLog'.split('\n'),
        ),
        persona: 'p1',
      );
      expect(
        inDialog(find.textContaining('当前会话尚未就绪：以下只按角色归属，未按会话收窄。')),
        findsOneWidget,
      );
      expect(inDialog(find.text('只有另一个会话选入的事实。')), findsOneWidget);
      expect(inDialog(find.text('只有另一个角色选入的事实。')), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('显示每轮选入/未装入与原因，点条目跳记忆链路，旧轮可折叠展开', (tester) async {
      memoryInjectionLoader = () async =>
          parseInjectionLogLines(_log.split('\n'));
      await pumpPage(tester);

      expect(find.byType(MemoryInjectionDialog), findsOneWidget);
      expect(inDialog(find.text('2026-12-11  09:30:05')), findsOneWidget);
      expect(inDialog(find.textContaining('日志选入 2 条')), findsOneWidget);
      expect(inDialog(find.text('外婆的生日改到周六在宁波过。')), findsOneWidget);
      expect(
        inDialog(find.text('命中块：这会儿想起来的 · 来源：记忆事实 · 署名：角色 · 88 字 · 旧日志没有逐条打分')),
        findsOneWidget,
      );
      expect(inDialog(find.textContaining('来源：记忆事实')), findsOneWidget);
      expect(inDialog(find.textContaining('署名：角色')), findsOneWidget);
      expect(inDialog(find.text('周五原定回宁波给外婆过生日。')), findsOneWidget);
      expect(
        inDialog(find.text('未装入原因：超出注入预算 · 命中块：这会儿想起来的 · 120 字 · 旧日志没有逐条打分')),
        findsOneWidget,
      );
      expect(
        inDialog(find.textContaining('预算已用 520 / 2048 字')),
        findsOneWidget,
      );
      expect(inDialog(find.textContaining('另有 1 条不在当前角色可见记忆')), findsOneWidget);

      // 旧的一轮默认折叠，点时间展开。
      expect(inDialog(find.text('外婆住在宁波。')), findsNothing);
      await tester.ensureVisible(inDialog(find.text('2026-12-11  09:20:03')));
      await tester.pump();
      await tester.tap(inDialog(find.text('2026-12-11  09:20:03')));
      await tester.pump();
      expect(inDialog(find.text('外婆住在宁波。')), findsOneWidget);
      expect(inDialog(find.textContaining('超出预算')), findsWidgets);

      // 从选入条目跳回对应事实的链路。
      await tester.ensureVisible(inDialog(find.text('外婆的生日改到周六在宁波过。')));
      await tester.pump();
      await tester.tap(inDialog(find.text('外婆的生日改到周六在宁波过。')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MemoryChainDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('新格式时间线展示逐条权重、召回路径与融合分，非召回条目标注无召回路径', (tester) async {
      await pumpDialog(
        tester,
        snapshot: _visibleSnapshot,
        timeline: parseInjectionLogLines(_scoredLog.split('\n')),
        persona: 'p1',
        sessionId: 'ondra-1',
      );
      expect(find.byType(MemoryInjectionDialog), findsOneWidget);
      expect(
        inDialog(
          find.text(
            '命中块：这会儿想起来的 · 来源：记忆事实 · 署名：角色 · 88 字'
            ' · 权重 500 · 召回路径 bigram → graph · 融合分 0.032787',
          ),
        ),
        findsOneWidget,
      );
      expect(
        inDialog(
          find.text(
            '未装入原因：超出注入预算 · 命中块：这会儿想起来的 · 120 字'
            ' · 权重 499 · 召回路径 bigram · 融合分 0.016',
          ),
        ),
        findsOneWidget,
      );
      expect(inDialog(find.text('打分与召回路径：旧日志没有逐条打分/路径明细')), findsNWidgets(2));

      await tester.ensureVisible(inDialog(find.text('2026-12-13  11:00:01')));
      await tester.pump();
      await tester.tap(inDialog(find.text('2026-12-13  11:00:01')));
      await tester.pump();
      expect(
        inDialog(
          find.text('命中块：不能忘的 · 来源：记忆事实 · 署名：你 · 45 字 · 权重 1100 · 无召回路径'),
        ),
        findsOneWidget,
      );
      expect(inDialog(find.text('打分与召回路径：旧日志没有逐条打分/路径明细')), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('新格式时间线展示逐通道路径与五/六因子明细，旧日志明确标注缺失', (tester) async {
      await pumpDialog(
        tester,
        snapshot: _visibleSnapshot,
        timeline: parseInjectionLogLines(
          '$_legacyLog\n$_detailLog'.split('\n'),
        ),
        persona: 'p1',
        sessionId: 'ondra-1',
      );
      expect(find.byType(MemoryInjectionDialog), findsOneWidget);
      expect(
        inDialog(
          find.text(
            '打分与召回路径：路径 bigram #1 raw 5.5 rrf 0.016393 | graph #2 raw 0.75 rrf 0.016129'
            ' · 五因子 语义 未记录 · 关键词 0.5 · 图谱 0.25 · 重要 0.8 · 新鲜 0.9'
            ' · 融合分 0.045 · 注入分 0.012346'
            ' · 六因子 层级 0.4 · 匹配 0.045 · 衰减 1 · 冷却 0.3 · 情绪 1.3 · 语境 1.5',
          ),
        ),
        findsOneWidget,
      );
      expect(
        inDialog(find.textContaining('打分与召回路径：路径 bigram #2 raw 未记录 rrf 未记录')),
        findsOneWidget,
      );

      await tester.ensureVisible(inDialog(find.text('2026-12-12  09:59:59')));
      await tester.pump();
      await tester.tap(inDialog(find.text('2026-12-12  09:59:59')));
      await tester.pump();
      expect(inDialog(find.text('打分与召回路径：旧日志没有逐条打分/路径明细')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('无日志/无注入记录时显示真实空态', (tester) async {
      memoryInjectionLoader = () async => const MemoryInjectionTimeline(
        turns: [],
        note: '还没有本机插件日志（ondra-code.log）；聊过一轮后内核会把记忆注入记账写在这里。',
      );
      await pumpPage(tester);
      expect(
        inDialog(find.textContaining('还没有本机插件日志（ondra-code.log）')),
        findsOneWidget,
      );
      expect(inDialog(find.textContaining('日志选入')), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('日志只有其他角色条目时如实说明并隐藏，不泄露事实', (tester) async {
      final raw = parseInjectionLogLines(
        '''
2026-12-11 09:00:00 INFO [ondra.prompt-inject] inject.budget=2048 entries=1 chars=100 dropped=0 over=no
2026-12-11 09:00:00 INFO [ondra.prompt-inject] inject.src id=mem:other block=recall lib=memory_fact by=model chars=30
'''
            .split('\n'),
      );
      memoryInjectionLoader = () async => raw;
      await pumpPage(tester);
      expect(
        inDialog(find.textContaining('但没有一条能对应当前角色的可见记忆')),
        findsOneWidget,
      );
      expect(inDialog(find.textContaining('日志选入 1 条')), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('新建对话切换会话后召回时间线自动刷新，不残留上一会话轮次', (tester) async {
      await tester.runAsync(personaClient.load);
      expect(personaClient.packs, isNotEmpty, reason: personaClient.error);
      final previousChat = foregroundChat.value;
      final client = ChatClient(
        transport: _SessionTransport('ondra-1'),
        history: MemoryChatHistoryStore(),
        desktopScope: (
          id: 'p1',
          database: 'test.db',
          emotionDatabase: 'test-emotion.db',
          original: false,
          sessions: () => <String>{},
        ),
      );
      addTearDown(() {
        foregroundChat.value = previousChat;
        client.dispose();
      });
      foregroundChat.value = client;
      expect(currentMemoryPersona, 'p1');
      expect(currentMemorySessionId, 'ondra-1');
      var loads = 0;
      Future<MemoryInjectionTimeline> loader() async {
        loads += 1;
        final session = currentMemorySessionId ?? '-';
        final fact = session == 'ondra-1' ? 'f1' : 'f3';
        return parseInjectionLogLines(
          '''
2026-12-12 10:00:0$loads INFO [ondra.prompt-inject] inject.budget=900 entries=1 chars=55 dropped=0 over=no session=$session persona=p1
2026-12-12 10:00:0$loads INFO [ondra.prompt-inject] inject.src id=mem:$fact block=recall lib=memory_fact by=model chars=45
'''
              .split('\n'),
        );
      }

      await pumpDialog(
        tester,
        snapshot: _attributionSnapshot,
        timeline: const MemoryInjectionTimeline(turns: []),
        loader: loader,
        persona: 'p1',
      );
      expect(loads, 1);
      expect(
        inDialog(find.textContaining('会话 ondra-1 · 角色 p1')),
        findsOneWidget,
      );
      expect(inDialog(find.text('外婆的生日改到周六在宁波过。')), findsOneWidget);

      await client.newConversation();
      await tester.pump();
      await tester.pump();
      expect(currentMemorySessionId, 'ondra-next');
      expect(loads, 2);
      expect(
        inDialog(find.textContaining('会话 ondra-next · 角色 p1')),
        findsOneWidget,
      );
      expect(inDialog(find.text('只有另一个会话选入的事实。')), findsOneWidget);
      expect(inDialog(find.text('外婆的生日改到周六在宁波过。')), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('召回时间线里跳记忆链路不叠第二层弹窗，并可返回时间线', (tester) async {
      memoryHistoryLoader = (_) async => const [];
      memoryEventLoader = ({
        required List<String> visibleIds,
        String? personaId,
        String? dbPath,
        bool? eventAnnotationsEnabled,
      }) async => const MemoryEventSnapshot.empty();
      await pumpDialog(
        tester,
        snapshot: _visibleSnapshot,
        timeline: parseInjectionLogLines(_attributedLog.split('\n')),
        persona: 'p1',
        sessionId: 'ondra-1',
      );
      expect(find.byType(OndraDialog), findsOneWidget);
      await tester.ensureVisible(inDialog(find.text('外婆的生日改到周六在宁波过。')));
      await tester.pump();
      await tester.tap(inDialog(find.text('外婆的生日改到周六在宁波过。')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MemoryChainDialog), findsOneWidget);
      // 仍然只有一层 OndraDialog：链路内容嵌在同一个弹窗里。
      expect(find.byType(OndraDialog), findsOneWidget);
      expect(find.text('返回时间线'), findsOneWidget);
      await tester.tap(find.text('返回时间线'));
      await tester.pump();
      expect(find.byType(MemoryChainDialog), findsNothing);
      expect(find.text('返回时间线'), findsNothing);
      expect(inDialog(find.text('外婆的生日改到周六在宁波过。')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);

    testWidgets('读取失败时给出降级说明', (tester) async {
      memoryInjectionLoader = () async => throw StateError('log read failed');
      await pumpPage(tester);
      expect(inDialog(find.textContaining('暂时读不到召回时间线')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: desktopFormFactor);
  });
}

class _SessionTransport implements DshTransport, ResumableDshTransport {
  _SessionTransport(this._sessionId);

  String? _sessionId;

  @override
  String? get sessionId => _sessionId;

  @override
  bool get isConnected => false;

  @override
  String? get modelConfigError => null;

  @override
  Stream<StepUsage> get usage => const Stream.empty();

  @override
  void resetSession() {
    _sessionId = 'ondra-next';
  }

  @override
  Future<void> connect() async {}

  @override
  Stream<String> send(
    String text, {
    List<ChatAttachment> attachments = const [],
  }) => const Stream.empty();

  @override
  void stop() {}

  @override
  void dispose() {}

  @override
  Future<void> close() async {}
}
