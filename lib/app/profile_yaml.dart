/// 装配层 patch 的纯文本模型与随包条目合并（无 IO、无业务状态）。
///
/// 从插件 UI 层下沉到 app 层，使 `runtime_seed_io` 不再反向依赖插件内部实现；
/// 行为与迁移前逐字一致。
library;

import 'dart:convert';

const profilePatchOff = '# ondra-plugin-off: ';

class ProfilePatchLine {
  ProfilePatchLine(this.text, this.eol);
  final String text;
  final String eol;
  String get logical =>
      text.startsWith(profilePatchOff) ? text.substring(profilePatchOff.length) : text;
  bool get managed => text.startsWith(profilePatchOff);
}

int profilePatchIndent(String line) => line.length - line.trimLeft().length;
bool profilePatchComment(String line) => line.trimLeft().startsWith('#');
bool profilePatchEmpty(String line) => line.trim().isEmpty || profilePatchComment(line);

Never profilePatchUnsupported(String reason) => throw FormatException('装配层无法安全编辑：$reason');

/// 只解析结构字段的单行标量。config 本身保持不透明，不尝试重写 YAML。
String profilePatchScalar(String text) {
  final value = text.trim();
  final quoted = RegExp(r'''^('(?:[^']|'')*'|"(?:[^"\\]|\\.)*")\s*(?:#.*)?$''')
      .firstMatch(value);
  if (quoted != null) {
    final token = quoted[1]!;
    if (token.startsWith("'")) {
      return token.substring(1, token.length - 1).replaceAll("''", "'");
    }
    try {
      return jsonDecode(token) as String;
    } catch (_) {
      profilePatchUnsupported('结构字段使用了不支持的转义');
    }
  }
  final plain = value.split(RegExp(r'\s+#')).first.trim();
  if (plain.isEmpty || RegExp(r'''[\s\[\]{}&*!|>,'"]''').hasMatch(plain)) {
    profilePatchUnsupported('结构字段不是受支持的单行标量');
  }
  return plain;
}

class ProfilePatchField {
  ProfilePatchField(this.line, this.end, this.value);
  final int line;
  int end;
  final String value;
}

class ProfilePatchEntry {
  ProfilePatchEntry(
    this.id,
    this.package,
    this.start,
    this.end,
    this.enabled,
    this.dependencies,
    this.parents,
    this.blockedReason,
    this.disabledLine,
  );
  final String id;
  final String package;
  final int start;
  final int end;
  final bool enabled;
  final Set<String> dependencies;
  final List<ProfilePatchEntry> parents;
  final String? blockedReason;
  final int? disabledLine;

  Set<String> get serviceNames => {
    id,
    package,
    if (package.startsWith('@ondra/cordis-plugin-'))
      package.substring('@ondra/cordis-plugin-'.length),
  };
}

/// 有意限定为 Cordis 的块式 patch：顶层 patch.insert -> 条目；只有
/// group: true 的 config 才递归为条目树。普通 config/models/items 永不遍历。
/// 不支持的结构拒绝写入，不能猜着改。保留每行原始换行与所有非目标字节。
class ProfilePatchDocument {
  ProfilePatchDocument(String source) {
    for (final m in RegExp(r'([^\r\n]*)(\r\n|\n|\r|$)').allMatches(source)) {
      if (m.group(0)!.isEmpty) continue;
      lines.add(ProfilePatchLine(m[1]!, m[2]!));
    }
    logical = lines.map((line) => line.logical).toList();
    _normalizeLegacy();
    for (final line in logical) {
      if (line.substring(0, profilePatchIndent(line)).contains('\t')) {
        profilePatchUnsupported('缩进包含制表符');
      }
    }
    _sequence(0, lines.length, 0, (start, end) {
      final fields = _fields(start, end, 0);
      final insert = fields['insert'];
      final managedFlow = logical
          .sublist(start, end)
          .any(
            (line) =>
                line.trim().startsWith('- {') &&
                jsonDecode(line.trim().substring(2)) is Map,
          );
      if (insert == null) {
        // 覆盖补丁可能改变最终 disabled/inject，不能仅改某个 insert 就声称成功。
        // 受管模型段会追加第二个 `- insert:`，里面是 JSON flow 条目；
        // 它不是插件开关，但要允许解析通过，否则整份 profile 不可管理。
        if (!managedFlow) {
          profilePatchUnsupported('存在非 insert 覆盖补丁');
        }
      }
      if (insert == null) return;
      final value = insert.value.split('#').first.trim();
      if (value == '[]') return;
      if (value.isNotEmpty) profilePatchUnsupported('insert 必须是块式列表');
      final child = _firstContent(insert.line + 1, insert.end);
      if (child == null) return;
      final indent = profilePatchIndent(logical[child]);
      if (indent < 2) profilePatchUnsupported('insert 列表缩进无效');
      _entries(insert.line + 1, insert.end, indent, const []);
    });
    final ids = <String>{};
    for (final entry in entries) {
      if (!ids.add(entry.id)) profilePatchUnsupported('重复插件 id：${entry.id}');
    }
  }

  final lines = <ProfilePatchLine>[];
  late final List<String> logical;
  final legacy = <int>{};
  final entries = <ProfilePatchEntry>[];

  // 兼容仓库里的 `# - id` / `#   name`，以及旧 UI 的逐行 `# name`。
  // 这里只生成逻辑行；是否是插件仍由 insert/group 树判定。
  void _normalizeLegacy() {
    final header = RegExp(r'^( *)# - id:');
    for (var i = 0; i < logical.length; i++) {
      if (lines[i].managed) continue;
      final match = header.firstMatch(logical[i]);
      if (match == null) continue;
      final base = match[1]!;
      logical[i] = '$base${logical[i].substring(base.length + 2)}';
      legacy.add(i);
      for (var j = i + 1; j < logical.length; j++) {
        final line = logical[j];
        if (line.startsWith('$base#   ')) {
          logical[j] = '$base${line.substring(base.length + 2)}';
          legacy.add(j);
        } else if (profilePatchIndent(line) > base.length &&
            line.trimLeft().startsWith('# name:')) {
          logical[j] = line.replaceFirst('# ', '');
          legacy.add(j);
        } else if (!profilePatchEmpty(line) && profilePatchIndent(line) <= base.length) {
          break;
        } else if (header.hasMatch(line)) {
          break;
        }
      }
    }
  }

  int? _firstContent(int start, int end) {
    for (var i = start; i < end; i++) {
      if (!profilePatchEmpty(logical[i])) return i;
    }
    return null;
  }

  void _sequence(
    int start,
    int end,
    int indent,
    void Function(int, int) visit,
  ) {
    var i = _firstContent(start, end);
    while (i != null) {
      if (profilePatchIndent(logical[i]) != indent ||
          !logical[i].substring(indent).startsWith('- ')) {
        profilePatchUnsupported('第 ${i + 1} 行不是预期层级的条目');
      }
      var next = i + 1;
      while (next < end &&
          (profilePatchEmpty(logical[next]) || profilePatchIndent(logical[next]) > indent)) {
        next++;
      }
      // 不把下一条前面的分节注释收入上一条；块内注释仍完整封装。
      var ownedEnd = next;
      while (ownedEnd > i + 1 && profilePatchEmpty(logical[ownedEnd - 1])) {
        ownedEnd--;
      }
      visit(i, ownedEnd);
      i = _firstContent(next, end);
    }
  }

  Map<String, ProfilePatchField> _fields(int start, int end, int indent) {
    final result = <String, ProfilePatchField>{};
    ProfilePatchField? previous;
    for (var i = start; i < end; i++) {
      var text = logical[i];
      if (profilePatchEmpty(text)) continue;
      if (i == start) {
        text = text.substring(indent + 2);
      } else {
        final depth = profilePatchIndent(text);
        if (depth > indent + 2) continue;
        if (depth != indent + 2) profilePatchUnsupported('第 ${i + 1} 行字段缩进无效');
        text = text.substring(depth);
      }
      final m = RegExp(r'^([a-zA-Z][\w-]*):(?:\s+(.*))?$').firstMatch(text);
      if (m == null) {
        // 受管模型段会写整条 `- {"id":...,"name":...}` JSON flow map。
        // 它是合法 YAML 条目，但不是可开关的插件；跳过即可，保留原字节。
        if (text.startsWith('{') && jsonDecode(text) is Map) continue;
        profilePatchUnsupported('第 ${i + 1} 行结构字段无法识别');
      }
      final key = m[1]!;
      if (result.containsKey(key)) profilePatchUnsupported('重复字段：$key');
      previous?.end = i;
      result[key] = previous = ProfilePatchField(i, end, m[2] ?? '');
    }
    return result;
  }

  Set<String> _dependencies(ProfilePatchField? field) {
    if (field == null) return {};
    final value = field.value.split(RegExp(r'\s+#')).first.trim();
    if (value.startsWith('[') && value.endsWith(']')) {
      final body = value.substring(1, value.length - 1).trim();
      return body.isEmpty ? {} : body.split(',').map(profilePatchScalar).toSet();
    }
    if (value.isNotEmpty && !value.startsWith('#')) {
      profilePatchUnsupported('inject 必须是块式列表/映射或单行列表');
    }
    final first = _firstContent(field.line + 1, field.end);
    if (first == null) return {};
    final indent = profilePatchIndent(logical[first]);
    final result = <String>{};
    for (var i = first; i < field.end; i++) {
      final text = logical[i];
      if (profilePatchEmpty(text)) continue;
      if (profilePatchIndent(text) < indent) profilePatchUnsupported('inject 缩进无效');
      if (profilePatchIndent(text) > indent) continue;
      final bare = text.trim();
      if (bare.startsWith('- ')) {
        result.add(profilePatchScalar(bare.substring(2)));
      } else {
        final m = RegExp(r'^([^:]+):(?:\s.*)?$').firstMatch(bare);
        if (m == null) profilePatchUnsupported('inject 映射无法识别');
        // optional 依赖同样保守保护，避免禁用后静默降级。
        result.add(profilePatchScalar(m[1]!));
      }
    }
    return result;
  }

  void _entries(int start, int end, int indent, List<ProfilePatchEntry> parents) {
    _sequence(start, end, indent, (start, end) {
      final fields = _fields(start, end, indent);
      if (!fields.containsKey('id')) profilePatchUnsupported('条目缺少 id');
      final id = profilePatchScalar(fields['id']!.value);
      final group =
          fields['group'] != null && profilePatchScalar(fields['group']!.value) == 'true';
      final package = fields['name'] == null
          ? ''
          : profilePatchScalar(fields['name']!.value);
      if (package.isEmpty && !group) profilePatchUnsupported('$id 缺少包名');
      final commented = lines[start].managed || legacy.contains(start);
      if (commented) {
        for (var i = start; i < end; i++) {
          if (!profilePatchEmpty(logical[i]) && !lines[i].managed && !legacy.contains(i)) {
            profilePatchUnsupported('$id 只注释了部分条目，请先修复遗留的子块');
          }
        }
      }
      final disabled =
          fields['disabled'] != null &&
          profilePatchScalar(fields['disabled']!.value) != 'false';
      // 注释一个锚点会使其他条目的 YAML 别名失效；未引入通用 YAML 解析器时
      // 宁可只读，也不能猜引用边界（字符串中的同形文本也保守锁定）。
      final hasReferences = logical
          .sublist(start, end)
          .any(
            (line) =>
                !profilePatchEmpty(line) &&
                RegExp(r'(^|[\s\[{:,&])[&*][\w-]+').hasMatch(line),
          );
      final optional = package == '@ondra/cordis-plugin-ondra-$id' &&
          id.startsWith('bot-');
      final disabledField = fields['disabled'];
      final editableDisabled = optional && !commented && disabledField != null &&
          RegExp(r'^\s*(true|false)(?:\s*#.*)?$').hasMatch(disabledField.value);
      final reason =
          profilePluginProtection(id, package) ??
          (hasReferences ? '含 YAML 锚点或别名，请在装配层管理' : null) ??
          (group ? '插件组不在此整体启停' : null) ??
          (disabledField != null && !editableDisabled ? '含 disabled 字段，请在装配层管理' : null) ??
          (parents.any((p) => !p.enabled) ? '父插件组未启用' : null);
      final entry = ProfilePatchEntry(
        id,
        package,
        start,
        end,
        !commented && !disabled && parents.every((p) => p.enabled),
        {
          ..._dependencies(fields['inject']),
          if (optional && id.startsWith('bot-') && id != 'bot-core') 'bot-core',
        },
        parents,
        reason,
        editableDisabled ? disabledField.line : null,
      );
      entries.add(entry);
      if (group && fields['config'] != null) {
        final config = fields['config']!;
        final value = config.value.split('#').first.trim();
        if (value == '[]') return;
        if (value.isNotEmpty) profilePatchUnsupported('插件组 config 必须是块式列表');
        final child = _firstContent(config.line + 1, config.end);
        if (child != null) {
          _entries(config.line + 1, config.end, profilePatchIndent(logical[child]), [
            ...parents,
            entry,
          ]);
        }
      }
    });
  }

  String toggle(ProfilePatchEntry entry, bool enabled) => [
    for (var i = 0; i < lines.length; i++)
      if (entry.disabledLine != null)
        '${i == entry.disabledLine ? lines[i].text.replaceFirst(RegExp(r'(true|false)'), enabled ? 'false' : 'true') : lines[i].text}${lines[i].eol}'
      else if (i >= entry.start && i < entry.end)
        '${enabled ? logical[i] : '$profilePatchOff${lines[i].text}'}${lines[i].eol}'
      else
        '${lines[i].text}${lines[i].eol}',
  ].join();
}

/// 把本次新增包的随包条目追加到用户装配层，保留已声明的插件和原有文本。
String appendBundledPluginEntries({
  required String current,
  required String bundled,
  required Set<String> packages,
}) {
  final target = ProfilePatchDocument(current);
  final stock = ProfilePatchDocument(bundled);
  final existing = target.entries
      .expand((entry) => [entry.id, entry.package])
      .toSet();
  final additions = <String>[];
  for (final entry in stock.entries) {
    if (entry.parents.isNotEmpty ||
        !packages.contains(entry.package) ||
        existing.contains(entry.id) ||
        existing.contains(entry.package)) {
      continue;
    }
    additions.addAll(
      stock.lines.sublist(entry.start, entry.end).map((line) => line.text),
    );
    existing.addAll([entry.id, entry.package]);
  }
  if (additions.isEmpty) return current;
  final eol = target.lines
      .firstWhere((line) => line.eol.isNotEmpty, orElse: () => ProfilePatchLine('', '\n'))
      .eol;
  final separator =
      current.isEmpty || current.endsWith('\n') || current.endsWith('\r')
      ? ''
      : eol;
  final merged =
      '$current$separator${['- insert:', ...additions, ''].join(eol)}';
  ProfilePatchDocument(merged);
  return merged;
}

/// 既按 id 也按包名保护，避免更换装配 id 后绕过保护。
String? profilePluginProtection(String id, String package) {
  const foundations = {
    'cordis',
    'dsh-base',
    'ondra-identity',
    'ondra-path-layout',
    'ondra-store',
    'ondra-storage',
    'ondra-store-sqlite',
    'ondra-store-json',
    'ondra-memory-core',
    'ondra-persona',
    'ondra-runtime',
    'ondra-process-host',
    'ondra-boot-settle',
    'ondra-config-schema',
    'ondra-privacy',
    'magpie',
    'ondra-dialogue',
    'ondra-dialogue-protocol',
  };
  final packageId = package.startsWith('@ondra/cordis-plugin-')
      ? package.substring('@ondra/cordis-plugin-'.length)
      : package;
  bool necessary(String value) =>
      foundations.contains(value) ||
      value.startsWith('ondra-persona-') ||
      value.startsWith('ondra-runtime-') ||
      value.startsWith('dsh-runtime') ||
      value == '@deepseek-ai/dsh' ||
      value.startsWith('@deepseek-ai/dsh-') ||
      value.startsWith('@cordisjs/');
  if (necessary(id) || necessary(packageId)) return '必要基础依赖，不允许在此启停';
  // 真正的 profile 默认关闭此后端：启用会抢占 sqlite，导致记忆只留在内存。
  if (id == 'ondra-store-memory' || packageId == 'ondra-store-memory') {
    return '内存后端会与持久化存储冲突，不允许在此启用';
  }
  return null;
}
