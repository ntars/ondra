import 'package:flutter/foundation.dart';

import '../../ondra-settings/ui/settings_client.dart';

/// The journal belongs to a chat client, never to the currently visible page.
/// It has no file writer. Each asynchronous producer holds its own turn handle.
class DeveloperJournal extends ChangeNotifier {
  DeveloperJournal({SettingsClient? settings})
    : _settings = settings ?? settingsClient;

  final SettingsClient _settings;
  final _turns = <InspectedTurn>[];
  final _events = <InspectionEvent>[];
  bool _listening = false;
  bool _disposed = false;
  bool _armed = false;
  int _next = 0;
  InspectedTurn? _active;
  static const capacity = 32;
  static const eventCapacity = 240;

  bool get enabled => !_disposed && _settings.developerMode;
  bool get armed => enabled && _armed;
  List<InspectedTurn> get turns => List.unmodifiable(_turns.reversed);
  List<InspectionEvent> get events => List.unmodifiable(_events.reversed);

  InspectedTurn? lookup(Object? id) {
    if (!enabled || id == null) return null;
    return _turns.where((turn) => identical(turn.id, id)).firstOrNull;
  }

  void _watch() {
    if (_listening) return;
    _listening = true;
    _settings.addListener(_modeChanged);
  }

  void _modeChanged() {
    if (!enabled) clear();
  }

  void arm(bool value) {
    if (!enabled || value == _armed) return;
    _watch();
    _armed = value;
    notifyListeners();
  }

  InspectedTurn? begin(int inputChars, int attachments) {
    if (!enabled) return null;
    _watch();
    _active?.finish('已中止');
    if (_armed) {
      // Only one turn may retain explicitly requested excerpts.
      for (final previous in _turns) {
        previous._forgetContent();
      }
    }
    final turn = InspectedTurn._(
      this,
      ++_next,
      inputChars,
      attachments,
      _armed,
    );
    _armed = false;
    _active = turn;
    _turns.add(turn);
    if (_turns.length > capacity) {
      final evicted = _turns.removeAt(0);
      evicted._forgetContent();
      _events.removeWhere((event) => event.turn == evicted.number);
    }
    turn.mark(
      '开始发送',
      '$inputChars 字${attachments == 0 ? '' : ' · $attachments 个附件'}',
    );
    return turn;
  }

  void interrupt() => _active?.finish('已中止');

  void note(String title, [String detail = '']) {
    if (!enabled) return;
    _watch();
    _record(InspectionEvent(title, detail));
  }

  void _record(InspectionEvent event) {
    _events.add(event);
    if (_events.length > eventCapacity) _events.removeAt(0);
    notifyListeners();
  }

  void clear() {
    if (!_listening) return;
    _settings.removeListener(_modeChanged);
    _listening = false;
    _armed = false;
    _active = null;
    for (final turn in _turns) {
      turn._forgetContent();
    }
    _events.clear();
    _turns.clear();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    clear();
    super.dispose();
  }
}

class InspectionEvent {
  InspectionEvent(this.title, this.detail, {this.turn, this.elapsed})
    : at = DateTime.now();
  final DateTime at;
  final int? turn;
  final Duration? elapsed;
  final String title;
  final String detail;
}

const inspectionFilterLabels = {
  'strip-draft': '草稿标记',
  'ai-self-expose': '身份表述',
  'hard-redline': '明确禁词',
  'relation-redline': '关系限制',
  'narration-trim': '旁白叙述',
  'emotion-consistency': '情绪表达',
  'repeat-4gram': '重复语句',
  'service-tone': '客服用语',
  'length-fallback': '回复长度',
};

class InspectedTurn {
  InspectedTurn._(
    this._journal,
    this.number,
    this.inputChars,
    this.attachments,
    this._content,
  );

  final DeveloperJournal _journal;
  final Object id = Object();
  final int number;
  final int inputChars;
  final int attachments;
  final DateTime started = DateTime.now();
  final _timer = Stopwatch()..start();
  bool _content;
  bool get content => _content;
  bool get active => identical(_journal._active, this) && _journal.enabled;
  String? get requestMode => !active
      ? null
      : content
      ? 'content'
      : 'summary';
  String outcome = '进行中';
  String? failure;
  Duration get elapsed => _timer.elapsed;
  Duration? firstVisible;
  int? kernelTurn;
  String? sessionId;
  int? outputChars;
  int? bubbles;
  final _events = <InspectionEvent>[];
  List<InspectionEvent> get events => List.unmodifiable(_events);
  final _reports = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> get reports => List.unmodifiable(_reports);
  Iterable<Map<String, dynamic>> parts(String stage) =>
      _reports.where((frame) => frame['stage'] == stage);
  Map<String, dynamic>? last(String stage) => parts(stage).lastOrNull;

  Map<String, dynamic>? routeFor(Map<String, dynamic> request) {
    final i = _reports.indexOf(request);
    if (i < 0 || i + 1 >= _reports.length) return null;
    final next = _reports[i + 1];
    return next['stage'] == 'route' ? next : null;
  }

  // The RPC fallback can be a generic StateError. Prefer the final,
  // structured decision from this turn over parsing the exception text.
  String? get blockedReason {
    final decision = _reports.lastOrNull;
    if (decision == null) return null;
    if (decision['stage'] == 'review' && decision['verdict'] == 'steer') {
      return '二次评审要求重新生成';
    }
    if (decision['stage'] != 'filter' || decision['regenerate'] != true) {
      return null;
    }
    final steps = decision['steps'];
    final hit = steps is List
        ? steps
              .whereType<Map>()
              .where((e) => e['after'] == 0 && e['before'] != 0)
              .firstOrNull
        : null;
    final name = inspectionFilterLabels[hit?['step'] ?? decision['blockedBy']];
    final why = name == null ? '回复过滤' : '「$name」检查';
    return decision['after'] == 0 && hit != null ? '$why移除了剩余正文' : '$why要求重新生成';
  }

  void mark(String title, [String detail = '']) {
    if (!active || _events.length >= 100) return;
    final event = InspectionEvent(
      title,
      detail,
      turn: number,
      elapsed: elapsed,
    );
    _events.add(event);
    _journal._record(event);
  }

  void firstOutput() {
    if (!active || firstVisible != null) return;
    firstVisible = elapsed;
    mark('收到首段正文');
  }

  // The transport checks the session and the prompt receipt first. The kernel
  // turn number is a further guard against late notifications and retries.
  void report(Object? data) {
    if (!active || data is! Map<String, dynamic> || _reports.length >= 40) {
      return;
    }
    final turn = data['turn'];
    if (turn is! int || (kernelTurn != null && kernelTurn != turn)) return;
    final title = switch (data['stage']) {
      'request' => data['followup'] == true ? '回忆后再次请求' : '模型请求',
      'route' => '网关转发',
      'response' => '模型返回',
      'filter' => '回复过滤',
      'review' => '二次评审',
      _ => null,
    };
    if (title == null) return;
    kernelTurn = turn;
    final part = Map<String, dynamic>.of(data);
    if (!content) _erase(part);
    _reports.add(part);
    final detail = switch (part['stage']) {
      'request' =>
        '${part['model'] ?? '未报告模型'} · ${part['messages'] ?? '—'} 条消息',
      'route' => '${part['provider']} · ${part['model']}',
      'response' => '${part['chars'] ?? '—'} 字 · ${part['elapsed'] ?? '—'} ms',
      'filter' => '${part['before'] ?? '—'} → ${part['after'] ?? '—'} 字',
      'review' => reviewLabel(part),
      _ => '',
    };
    mark(title, detail);
  }

  void finish(String state, {int? chars, int? segments, String? reason}) {
    if (!active) return;
    _timer.stop();
    outcome = state;
    outputChars = chars;
    bubbles = segments;
    failure = reason == null ? null : blockedReason ?? reason;
    mark(state, failure ?? (chars == null ? '' : '$chars 字 · $segments 段'));
    _journal._active = null;
  }

  static void _erase(Map<String, dynamic> part) {
    for (final key in const [
      'input',
      'raw',
      'system',
      'beforeText',
      'afterText',
      'recall',
    ]) {
      part.remove(key);
    }
  }

  void _forgetContent() {
    if (!_content) return;
    _content = false;
    for (final part in _reports) {
      _erase(part);
    }
  }
}

String reviewLabel(Map<String, dynamic> report) {
  switch (report['reason']) {
    case 'disabled':
      return '未开启';
    case 'no-gateway':
      return '评审服务未接通，已放行';
    case 'unparsable':
      return '无法解析评分，已放行';
    case 'gateway-error':
      return '评审调用失败，已放行';
  }
  return switch (report['verdict']) {
    'steer' => '要求重新生成',
    'pass' => '通过',
    'skipped' => '已跳过',
    'round-limit' => '达到评审次数上限',
    'degraded' => '评审不可用',
    _ => '未报告结果',
  };
}

/// Store a classification, never error.toString(): provider errors can contain
/// headers, partial requests, attachment paths and unredacted server responses.
String inspectionFailure(Object error) {
  final message = '$error';
  final code = RegExp(r'\b(?:ONDRA_[A-Z_]{2,72}|CONTEXT_WINDOW_EXCEEDED)\b')
      .firstMatch(message)
      ?.group(0);
  if (code != null) return code;
  if (message.contains('超时') || message.contains('Timeout')) return '等待超时';
  if (message.contains('附件')) return '附件读取失败';
  if (message.contains('连接') || message.contains('Socket')) return '连接异常';
  if (message.contains('401') || message.contains('鉴权')) return '身份验证失败';
  if (message.contains('429')) return '请求过于频繁';
  return '请求失败（${error.runtimeType}）';
}
