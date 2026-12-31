import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/app/i18n.dart';

/// 语言包与 i18n 层的验收。
///
/// 这一层的核心承诺是「缺条目回落原文，不是空白」，所以测试分两类：
/// 1. 行为：词条命中、缺词条回落、插值、未知语言回落中文；
/// 2. 内容：语言包里的键必须是代码里**真实出现**的中文字符串。
///    第 2 条是最容易腐烂的——译文写好了但没人调用，或者键被改了中文
///    却忘了改语言包，两种情况都不会报错，只会让翻译悄悄失效。
/// en.json 不应给自己作证：随包数据里的中文文案只认业务 JSON，
/// 语言包目录（`assets/locales/`）本身排除在外。
String _assetSourceText(Directory assetsDir) {
  final localeRoot = '${assetsDir.path}/locales'.replaceAll(r'\', '/');
  final files = assetsDir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .where((f) => !f.path.replaceAll(r'\', '/').startsWith('$localeRoot/'));
  return files.map((f) => f.readAsStringSync()).join('\n');
}

/// 扫出 lib/ 里的中文单引号字面量，并把相邻字面量按 Dart 语义拼接起来。
///
/// 只扫单引号字面量是仓库的既有约束（界面文案统一用单引号）；相邻字面量
/// 在 Dart 里会在编译期拼成一整句，不拼就会把 `body: '第一句' '第二句'`
/// 这类真正在用的译文误报成孤儿。
Set<String> _chineseLiteralKeys(Directory libDir) {
  final lit = RegExp(r"'([^'\\\n]*[\u4e00-\u9fa5][^'\\\n]*)'");
  final out = <String>{};
  for (final entity in libDir.listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    var src = entity.readAsStringSync();
    // 注释里的中文不是界面文案，去掉再扫——否则一条注释就能
    // 让一个写错的键「看起来有出处」。
    src = src.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
    src = src.replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');
    final matches = lit.allMatches(src).toList();
    var i = 0;
    while (i < matches.length) {
      final group = <String>[matches[i].group(1)!];
      var previousEnd = matches[i].end;
      var j = i + 1;
      while (j < matches.length &&
          src.substring(previousEnd, matches[j].start).trim().isEmpty) {
        group.add(matches[j].group(1)!);
        previousEnd = matches[j].end;
        j += 1;
      }
      out.add(group.join());
      out.addAll(group);
      i = j;
    }
  }
  return out;
}

/// 关系阶段名由内核 relationship 插件返回（`STAGE_ZH`），界面经 `Text`
/// 包装器按原文翻译；它们不在 `lib/*.dart` 的字面量里，显式保留。
const Set<String> _dynamicLocaleKeys = {'初识', '熟络', '亲近', '相知', '深厚'};

List<String> _orphanKeys(
  Map<String, String> table, {
  required Set<String> literalKeys,
  required String assetText,
  Set<String> dynamicKeys = const {},
}) => [
  for (final key in table.keys)
    if (!key.startsWith('_') &&
        !literalKeys.contains(key) &&
        !assetText.contains(key) &&
        !dynamicKeys.contains(key))
      key,
];

void main() {
  // `load()` 走 `rootBundle`，读资源前必须有 binding。
  // 没有这一行时 `load` 会静默回落中文（它自己 catch 住了），
  // 于是所有断言都变成「在测中文」——看起来全过，实际一条没测到。
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OndraI18n 行为', () {
    setUp(() => OndraI18n.instance.load('zh'));

    test('原文语言下 tr 原样返回，不查表', () async {
      await OndraI18n.instance.load('zh');
      expect(OndraI18n.instance.isSource, isTrue);
      expect(t('设置'), '设置');
      expect(OndraI18n.instance.entryCount, 0);
    });

    test('缺词条时回落原文，不是空串', () async {
      await OndraI18n.instance.load('en');
      // `en.json` 里没有这一条。
      expect(t('这句话语言包里没有'), '这句话语言包里没有');
    });

    test('插值：{name} 被替换，未给变量时保留占位符原样', () async {
      await OndraI18n.instance.load('en');
      // 词条里带了 {n} 的那一条。
      const zh = '应用内打开的网页只能来自这份清单；当前 {n} 个站点';
      expect(t(zh, {'n': 3}), contains('3'));
      expect(t(zh, {'n': 3}), isNot(contains('{n}')));
      // 不给变量时不该把 {n} 吃掉——那样反而看不出哪里没填。
      expect(t(zh), contains('{n}'));
    });

    test('不认识的语言代码回落中文', () async {
      await OndraI18n.instance.load('tlh');
      expect(OndraI18n.instance.code, 'zh');
      expect(OndraI18n.instance.isSource, isTrue);
    });

    test('切语言会通知监听者，界面才能跟着重建', () async {
      await OndraI18n.instance.load('zh');
      var notified = 0;
      void listener() => notified += 1;
      OndraI18n.instance.addListener(listener);
      addTearDown(() => OndraI18n.instance.removeListener(listener));

      await OndraI18n.instance.load('en');
      expect(notified, greaterThan(0));
    });
  });

  group('语言包内容', () {
    Map<String, String> readEn() {
      final raw = File('assets/locales/en.json').readAsStringSync();
      final parsed = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final e in parsed.entries)
          if (e.value is String) e.key: e.value as String,
      };
    }

    test('en.json 是合法 JSON，且没有空译文', () {
      final table = readEn();
      expect(table, isNotEmpty);
      // 语言名用该语言自身书写，这是通行做法（BCP 47 / CLDR 的
      // 「语言自称」）：中文选项在英文界面里也写「简体中文」，
      // 法语写「Français」。用英文拼出来（"Simplified Chinese"）
      // 反而让看不懂英文的人认不出自己该选哪个。
      const selfNamed = {'简体中文'};
      for (final e in table.entries) {
        // 下划线开头的是说明字段，允许为空。
        if (e.key.startsWith('_')) continue;
        expect(e.value.trim(), isNotEmpty, reason: '键「${e.key}」的译文是空的');
        if (selfNamed.contains(e.value)) continue;
        // 译文里不该还留着大段中文——那就是没翻。
        final hasCjk = RegExp(r'[\u4e00-\u9fa5]').hasMatch(e.value);
        expect(hasCjk, isFalse, reason: '键「${e.key}」的译文里还有中文：${e.value}');
      }
    });

    test('插值占位符两边一致：中文键里有 {x}，译文里也要有', () {
      final table = readEn();
      final placeholder = RegExp(r'\{(\w+)\}');
      for (final e in table.entries) {
        if (e.key.startsWith('_')) continue;
        final inKey = placeholder
            .allMatches(e.key)
            .map((m) => m.group(1))
            .toSet();
        final inVal = placeholder
            .allMatches(e.value)
            .map((m) => m.group(1))
            .toSet();
        expect(
          inVal,
          inKey,
          reason:
              '键「${e.key}」的占位符与译文不一致：'
              '键里 $inKey，译文里 $inVal——少一个就会把 {n} 原样显示给用户',
        );
      }
    });

    test('语言包里每一条都能被 assets 找到（pubspec 声明了目录）', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(
        pubspec.contains('- assets/locales/'),
        isTrue,
        reason:
            'pubspec.yaml 的 assets 段没有声明 assets/locales/，'
            '装出来的包读不到语言包，会静默回落中文',
      );
      expect(File('assets/locales/en.json').existsSync(), isTrue);
    });

    test('语言包的每个键都是代码里真实出现的中文字面量', () {
      // 这条防的是「写了译文但永远不会被用到」。
      // 键是原文而不是 `nav.status` 这样的符号，好处是翻译即增量；
      // 代价是键写错时**不会报错**，只会永远命不中——症状是
      // 「这个界面切了英文没变化」，而没有任何一处提示为什么。
      //
      // 所以这里反过来扫一遍源码：语言包的键必须能在 `lib/` 的
      // 中文单引号字面量里找到。找不到就说明这条译文的原文写错了，
      // 或者那个文案已经被改掉、译文成了孤儿。
      final table = readEn();
      final sources = _chineseLiteralKeys(Directory('lib'));
      // 还有一类文案不在代码里，而在随包数据里：插件的名字、层级与职责
      // 写在 `assets/plugins/manifest.json`，界面照清单渲染。它们同样要译，
      // 所以扫完 lib/ 再把业务 assets 里的 JSON 文本并进来。语言包目录
      // 自己不能算来源——否则 en.json 里的每一条都能给自己作证，检查形同虚设。
      final assets = _assetSourceText(Directory('assets'));
      expect(sources, isNotEmpty, reason: '没扫到任何中文文案，扫描逻辑坏了');

      final orphans = _orphanKeys(
        table,
        literalKeys: sources,
        assetText: assets,
        dynamicKeys: _dynamicLocaleKeys,
      );
      expect(
        orphans,
        isEmpty,
        reason:
            '这些键在 lib/ 里找不到对应的中文字面量，'
            '永远不会被 t() 命中：$orphans',
      );
    });

    test('反证：语言包不能给自己作证，相邻字面量与动态阶段名按规则处理', () {
      final tmp = Directory.systemTemp.createTempSync('ondra-i18n-probe-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final lib = Directory('${tmp.path}/lib')..createSync();
      File('${lib.path}/sample.dart').writeAsStringSync(
        "const a = '前半句'\n  '后半句';\n",
      );
      final assets = Directory('${tmp.path}/assets')..createSync();
      Directory('${assets.path}/locales').createSync();
      File('${assets.path}/locales/en.json').writeAsStringSync(
        '{"孤立词条": "orphan"}',
      );
      Directory('${assets.path}/plugins').createSync();
      File('${assets.path}/plugins/manifest.json').writeAsStringSync(
        '{"desc": "清单词条"}',
      );

      final literals = _chineseLiteralKeys(lib);
      expect(literals, contains('前半句后半句'));
      final assetText = _assetSourceText(assets);
      expect(assetText, contains('清单词条'));
      expect(assetText, isNot(contains('孤立词条')));

      final orphans = _orphanKeys(
        const {
          '孤立词条': 'orphan',
          '清单词条': 'from manifest',
          '前半句后半句': 'joined literals',
          '初识': 'dynamic stage',
        },
        literalKeys: literals,
        assetText: assetText,
        dynamicKeys: _dynamicLocaleKeys,
      );
      expect(orphans, ['孤立词条']);
    });
  });
}
