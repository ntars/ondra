import 'package:material_ui/material_ui.dart' hide Text;
import 'package:ondra/app/i18n.dart' show t;
import 'package:ondra/design/dialog.dart';
import 'package:ondra/design/form_factor.dart';
import 'package:ondra/design/glyph.dart';
import 'package:ondra/design/primitives.dart';
import 'package:ondra/design/skin.dart';
import 'package:ondra/design/text_i18n.dart';
import 'package:ondra/design/tokens.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';

import 'weekly_schedule.dart';
import 'weekly_schedule_dialogs.dart';

class DailyLifePane extends StatelessWidget {
  const DailyLifePane({
    super.key,
    this.desktopSettings = false,
    this.setupPersona,
  });

  final bool desktopSettings;
  // 仅从开关首次建表时携带角色，普通配置不能顺带开启运行。
  final String? setupPersona;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Object>(
    valueListenable: foregroundHistory,
    builder: (context, binding, _) {
      final client = chatClient;
      final owner = client.historyPersonaId;
      final setup = owner == null || setupPersona == owner ? setupPersona : null;
      return _RoleLife(
        key: ValueKey((binding, setup)),
        client: client,
        desktopSettings: desktopSettings,
        setupPersona: setup,
      );
    },
  );
}

class _RoleLife extends StatefulWidget {
  const _RoleLife({
    super.key,
    required this.client,
    required this.desktopSettings,
    required this.setupPersona,
  });
  final ChatClient client;
  final bool desktopSettings;
  final String? setupPersona;
  @override
  State<_RoleLife> createState() => _DailyLifePaneState();
}

class _DailyLifePaneState extends State<_RoleLife> {
  late final _client = widget.client;
  final _optionsFocus = FocusNode(debugLabel: '生活选项');
  LifeRecord? _week;
  LifeRecord? _draft;
  String? _error;
  String _instruction = '';
  bool _busy = false;

  LifeRecord get _shown => (_draft?['week'] as LifeRecord?) ?? _week!;
  List<LifeRecord> get _days => lifeRecords(_shown['days']);
  List<LifeRecord> get _rules => lifeRecords(_shown['rules']);
  List<String> get _dates => _days.map((day) => day['date'] as String).toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _optionsFocus.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Bad state: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load([String? date]) => _run(() async {
    final value = await _client.dailyLife({
      'action': 'week',
      'date': ?date,
      'personaId': ?widget.setupPersona,
    });
    _showWeek(value);
  });

  Map<String, Object?> _request(
    String action, [
    Map<String, Object?> extra = const {},
  ]) => _weekRequest(_week!, action, extra);

  void _showWeek(LifeRecord value) {
    if (!mounted) return;
    setState(() {
      _week = value;
      _draft = null;
      _instruction = '';
    });
  }

  void _changeWeek(int direction) {
    final monday = DateTime.parse('${_week!['weekStart']}T00:00:00Z');
    final date = monday.add(Duration(days: 7 * direction));
    _load(date.toIso8601String().substring(0, 10));
  }

  Future<void> _model(bool generating) async {
    final instruction = await OndraDialog.show<String>(
      context,
      WeeklyModelDialog(
        generating: generating,
        dateLabel: _dateLabel(_week!),
        instruction: _instruction,
      ),
    );
    if (!mounted || instruction == null) return;
    _instruction = instruction;
    await _run(() async {
      final draft = await _client.dailyLife(
        _request('draft', {
          'instruction': instruction.isEmpty
              ? '按人设生成这一周的日程安排，保留已有事项，适当补充空档。'
              : instruction,
        }),
      );
      if (!mounted) return;
      final question = draft['question'] as String?;
      setState(() {
        if (question == null) _draft = draft;
        _error = question;
      });
    });
  }

  bool get _starting =>
      widget.setupPersona != null &&
      widget.setupPersona == _week?['personaId'] &&
      _week?['mode'] == 'legacy';

  Future<void> _save() => _run(() async {
    final starting = _starting;
    if (starting && _rules.isEmpty) {
      throw StateError('请至少添加一项安排再开启每日生活');
    }
    final week = await _client.dailyLife(
      _request('save', {
        'rules': _rules,
        'enable': widget.desktopSettings
            ? starting
            : _week!['mode'] == 'legacy',
      }),
    );
    _showWeek(week);
    if (mounted) {
      OndraToast.show(context, starting ? '日程已保存，每日生活已开启' : '日程已保存', ok: true);
    }
  });

  void _addFirstItem() {
    final today = _shown['today'] as String;
    final date = _dates.contains(today) ? today : _dates.first;
    final now = _shown['nowMinute'] as int? ?? 0;
    final start = date == today ? ((now ~/ 30 + 1) * 30).clamp(540, 1439) : 540;
    _editItem(date, start);
  }

  Future<void> _editItem(String date, int minute, [LifeRecord? item]) async {
    final edit = await OndraDialog.show<LifeRecord>(
      context,
      ScheduleItemDialog(
        dates: _dates,
        today: _shown['today'] as String,
        date: date,
        startMinute: minute,
        item: item,
      ),
    );
    if (!mounted || edit == null) return;
    final rules = _rules.toList();
    final ruleId = item?['ruleId'];
    final index = ruleId == null
        ? -1
        : rules.indexWhere((rule) => rule['id'] == ruleId);
    final original = index >= 0 ? rules[index] : null;
    final replaces = original?['scope'] == 'date'
        ? original!['replaces']
        : ruleId;
    final newDate = edit['date'] as String? ?? date;
    final removed = edit['remove'] == true;

    if (replaces != null && (removed || newDate != date)) {
      final cancelled = <String, dynamic>{
        ...?original,
        if (original?['scope'] != 'date') 'id': null,
        'scope': 'date',
        'date': date,
        'replaces': replaces,
        'cancelled': true,
        'title': item!['title'],
        'place': item['place'],
        'start': lifeTime(item['startMinute'] as int),
        'end': lifeTime(item['endMinute'] as int),
      };
      if (original?['scope'] == 'date') {
        rules[index] = cancelled;
      } else {
        rules.add(cancelled);
      }
    } else if (removed && index >= 0) {
      rules.removeAt(index);
    }
    if (!removed) {
      final repeat = edit['repeat'] == true;
      final replaceInPlace =
          original?['scope'] == 'date' && (replaces == null || newDate == date);
      final rule = <String, dynamic>{
        ...edit,
        if (replaceInPlace) 'id': original!['id'],
        'scope': repeat ? 'weekly' : 'date',
        if (repeat) 'from': newDate,
        if (repeat) 'days': [DateTime.parse(newDate).weekday],
        if (replaces != null && newDate == date) 'replaces': replaces,
      };
      if (replaceInPlace) {
        rules[index] = rule;
      } else {
        rules.add(rule);
      }
    }
    await _run(() async {
      final preview = await _client.dailyLife(
        _request('preview', {'rules': rules}),
      );
      if (mounted) setState(() => _draft = preview);
    });
  }

  void _openItem(String date, LifeRecord item) {
    if (_busy) return;
    if (item['status'] == 'planned' &&
        item['ruleId'] != null &&
        date.compareTo(_shown['today'] as String) >= 0) {
      _editItem(date, item['startMinute'] as int, item);
      return;
    }
    _showItemDetails(date, item);
  }

  Future<void> _showItemDetails(String date, LifeRecord item) async {
    final canRecord =
        _draft == null &&
        _week!['mode'] == 'enabled' &&
        (date == _week!['today'] || item['canReportResult'] == true) &&
        ['active', 'awaiting-result'].contains(item['status']) &&
        item['needsResult'] == true;
    final action = await OndraDialog.show<bool>(
      context,
      OndraDialog(
        title: item['title'] as String,
        body: [
          '$date  ${lifeTime(item['startMinute'] as int)}–${lifeTime(item['endMinute'] as int)}',
          '${item['place']} · ${lifeStatus[item['status']]}',
          if (item['goal'] != null) '${t('想做的事')} · ${item['goal']}',
          if (item['change'] != null) item['change'],
          if (item['result'] != null && item['result'] != item['change'])
            item['result'],
        ].join('\n'),
        actions: [
          const OndraDialogButton(label: '关闭'),
          if (canRecord)
            const OndraDialogButton(label: '登记结果', filled: true, value: true),
        ],
      ),
    );
    if (action == true && mounted) await _recordChange(item);
  }

  Future<void> _recordChange([LifeRecord? item]) async {
    final input = await OndraDialog.show<LifeRecord>(
      context,
      _LifeChangeDialog(item: item),
    );
    if (!mounted || input == null) return;
    await _run(() async {
      await _client.dailyLife(_request('change', input));
      final value = await _client.dailyLife(
        _request('week', {'date': _week!['weekStart']}),
      );
      _showWeek(value);
    });
  }

  Future<void> _openExtras(bool canRecord) async {
    final week = _week!;
    final binding = foregroundHistory.value;
    final options = _lifeOptions(
      week,
      canRecord: canRecord,
      showToggle: !widget.desktopSettings,
    );
    final action = await OndraDialog.show<String>(
      context,
      ondraIsAndroid ? FocusScope(autofocus: true, child: options) : options,
    );
    if (!mounted) return;
    if (action == null || action == 'diary') {
      if (action == 'diary') {
        await _showLifeDiary(context, _client, week: week);
      }
      // 生活选项已出栈，日记退出后要回到原周表，触摸打开时也一样。
      if (!ondraIsAndroid ||
          !mounted ||
          !identical(_week, week) ||
          foregroundHistory.value != binding ||
          ModalRoute.of(context)?.isCurrent != true ||
          !_optionsFocus.canRequestFocus) {
        return;
      }
      final target = _optionsFocus.context;
      if (target == null || !target.mounted) return;
      _optionsFocus.requestFocus();
      await Scrollable.ensureVisible(target);
    } else if (action == 'record') {
      await _recordChange();
    } else {
      await _run(() async {
        _showWeek(await _applyLifeOption(context, _client, week, action));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = OndraSkin.of(context);
    final week = _week;
    if (week == null) {
      return Center(
        child: _error == null
            ? const CircularProgressIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, style: ondraText(13, color: skin.ink60)),
                  const SizedBox(height: 10),
                  OndraSmallButton(label: '重新读取', onTap: _busy ? null : _load),
                ],
              ),
      );
    }
    final hasItems = _days.any((day) => lifeRecords(day['items']).isNotEmpty);
    final editing = _draft != null;
    final canEdit =
        !_busy &&
        (week['weekEnd'] as String).compareTo(week['today'] as String) >= 0;
    final conflicts = lifeRecords(_draft?['conflicts']);
    final currentWeek = _dates.contains(week['today']);
    final openOptions = _busy || editing
        ? null
        : () => _openExtras(currentWeek && week['mode'] == 'enabled');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          runSpacing: 4,
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _weekArrow(
                  '上一周',
                  Glyphs.chevronLeft,
                  _busy || editing ? null : () => _changeWeek(-1),
                ),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _dateLabel(week),
                        style: ondraText(
                          OndraType.title,
                          weight: OndraWeight.strong,
                          color: skin.ink,
                          height: 22 / 16,
                        ),
                      ),
                    ),
                  ),
                ),
                _weekArrow(
                  '下一周',
                  Glyphs.chevronRight,
                  _busy || editing ? null : () => _changeWeek(1),
                ),
                if (!currentWeek)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: OndraSmallButton(
                      label: '本周',
                      height: 28,
                      filled: false,
                      onTap: _busy || editing ? null : _load,
                    ),
                  ),
              ],
            ),
            if (widget.desktopSettings && ondraIsAndroid)
              OutlinedButton(
                focusNode: _optionsFocus,
                onPressed: openOptions,
                style:
                    OutlinedButton.styleFrom(
                      foregroundColor: skin.ink80,
                      minimumSize: const Size(48, 48),
                      textStyle: ondraText(13, weight: 500),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(OndraRadius.md),
                      ),
                    ).copyWith(
                      side: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.focused)
                            ? const BorderSide(
                                color: OndraColor.sendBlue,
                                width: 2,
                              )
                            : BorderSide(color: skin.line),
                      ),
                    ),
                child: const Text('生活选项'),
              )
            else if (widget.desktopSettings)
              OndraSmallButton(
                label: '生活选项',
                height: 28,
                filled: false,
                onTap: openOptions,
              )
            else
              GlyphButton(
                glyph: Glyphs.more,
                tooltip: '更多操作',
                onTap: openOptions,
              ),
          ],
        ),
        const SizedBox(height: 9),
        Wrap(
          spacing: 7,
          runSpacing: 5,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (editing) ...[
              OndraSmallButton(
                label: _starting ? '保存并开启' : '保存安排',
                onTap: _busy || conflicts.isNotEmpty ? null : _save,
              ),
              OndraSmallButton(
                label: '放弃草稿',
                filled: false,
                onTap: _busy
                    ? null
                    : () => setState(() {
                        _draft = null;
                        _error = null;
                      }),
              ),
              Text('草稿预览', style: ondraText(11, color: skin.ink60)),
            ] else ...[
              OndraSmallButton(
                label: hasItems ? '用模型调整' : '生成本周日程',
                onTap: canEdit ? () => _model(!hasItems) : null,
              ),
              if (canEdit && !hasItems)
                OndraSmallButton(
                  label: '新增安排',
                  filled: false,
                  onTap: _addFirstItem,
                ),
              if (canEdit && hasItems)
                Text(
                  '点击事项可修改，点击空白时段可添加',
                  style: ondraText(12, color: skin.ink60),
                ),
              if (widget.desktopSettings && week['mode'] == 'legacy')
                Text(
                  _starting ? '先添加或生成安排，保存后开启每日生活' : '每日生活未开启，保存后可在插件列表开启',
                  style: ondraText(12, color: skin.ink60),
                ),
              if (week['mode'] == 'paused')
                Text('生活运行已暂停', style: ondraText(12, color: skin.ink60)),
            ],
          ],
        ),
        SizedBox(
          height: 8,
          child: _busy ? const LinearProgressIndicator(minHeight: 2) : null,
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Text(
              _error!,
              style: ondraText(12, color: OndraColor.danger),
            ),
          ),
        if (conflicts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Text(
              '${conflicts.first['date']} ${conflicts.first['text']}',
              style: ondraText(12, color: OndraColor.danger),
            ),
          ),
        Expanded(
          child: WeeklySchedule(
            days: _days,
            today: _shown['today'] as String,
            onEmptySlot: canEdit ? _editItem : null,
            onItem: _openItem,
          ),
        ),
      ],
    );
  }

  Widget _weekArrow(String label, String icon, VoidCallback? action) => Tooltip(
    message: label,
    child: IconButton(
      onPressed: action,
      style: IconButton.styleFrom(
        minimumSize: const Size(30, 30),
        padding: EdgeInsets.zero,
      ),
      icon: Glyph(icon, size: 15, color: OndraSkin.of(context).ink60),
    ),
  );

  static String _dateLabel(LifeRecord week) {
    final from = DateTime.parse(week['weekStart'] as String);
    final to = DateTime.parse(week['weekEnd'] as String);
    final endYear = to.year == from.year ? '' : '${to.year} 年 ';
    return '${from.year} 年 ${from.month}/${from.day} – $endYear${to.month}/${to.day}';
  }
}

class _LifeChangeDialog extends StatefulWidget {
  const _LifeChangeDialog({this.item});
  final LifeRecord? item;

  @override
  State<_LifeChangeDialog> createState() => _LifeChangeDialogState();
}

class _LifeChangeDialogState extends State<_LifeChangeDialog> {
  String _text = '';
  bool _checked = true;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return OndraDialog(
      title: item == null ? '记录今天的变动' : '登记结果',
      content: Column(
        children: [
          OndraField(
            hint: item == null ? '发生了什么' : '实际结果',
            onChanged: (value) => setState(() => _text = value),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(item == null ? '影响今天余下的安排' : '已办成'),
              OndraSwitch(
                value: _checked,
                onChanged: (value) => setState(() => _checked = value),
              ),
            ],
          ),
        ],
      ),
      actions: [
        const OndraDialogButton(label: '取消'),
        OndraSmallButton(
          label: '保存',
          onTap: _text.trim().isEmpty
              ? null
              : () {
                  OndraDialog.close(context, <String, dynamic>{
                    'text': _text.trim(),
                    if (item != null) ...{
                      'resultFor': item['id'],
                      'success': _checked,
                    } else
                      'blocks': _checked,
                  });
                },
        ),
      ],
    );
  }
}

Map<String, Object?> _weekRequest(
  LifeRecord week,
  String action, [
  Map<String, Object?> extra = const {},
]) => {
  'action': action,
  'personaId': week['personaId'],
  'revision': week['revision'],
  'weekStart': week['weekStart'],
  ...extra,
};

Widget _weekDiary(ChatClient client, LifeRecord week) {
  final today = week['today'] as String;
  final dates = lifeRecords(week['days'])
      .map((day) => day['date'] as String)
      .toList();
  return _WeeklyDiary(
    client: client,
    dates: dates,
    initial: dates.contains(today) ? today : dates.first,
    personaId: week['personaId'] as String,
  );
}

Widget _lifeOptions(
  LifeRecord week, {
  required bool showToggle,
  bool canRecord = false,
}) {
  final enabled = week['mode'] != 'paused';
  final supplement = week['autoSupplement'] != false;
  final sharing = week['supplementShared'] == true;
  return OndraDialog(
    title: showToggle ? '更多操作' : '生活选项',
    content: Column(
      children: [
        _extraSwitch('模型自动补充当天安排', supplement, 'auto-supplement'),
        const SizedBox(height: 10),
        _extraSwitch('所有角色共用此设置', sharing, 'auto-supplement-sharing'),
      ],
    ),
    actions: [
      const OndraDialogButton(label: '日记', value: 'diary'),
      if (canRecord) const OndraDialogButton(label: '记录变动', value: 'record'),
      if (showToggle && (enabled || lifeRecords(week['rules']).isNotEmpty))
        OndraDialogButton(
          label: enabled ? '暂停生活运行' : '恢复生活运行',
          value: 'toggle',
        ),
      const OndraDialogButton(label: '关闭'),
    ],
  );
}

Widget _extraSwitch(String label, bool value, String action) => Builder(
  builder: (context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: ondraText(13, color: OndraSkin.of(context).ink),
        ),
      ),
      Semantics(
        label: label,
        toggled: value,
        child: OndraSwitch(
          value: value,
          onChanged: (_) => OndraDialog.close(context, action),
        ),
      ),
    ],
  ),
);

Future<LifeRecord> _applyLifeOption(
  BuildContext context,
  ChatClient client,
  LifeRecord week,
  String action,
) async {
  final (key, enabled, message) = switch (action) {
    'toggle' => ('enable', week['mode'] == 'paused', null),
    'auto-supplement' => (
      action,
      week['autoSupplement'] == false,
      week['autoSupplement'] == false ? '已开启每日自动补充' : '已关闭每日自动补充',
    ),
    'auto-supplement-sharing' => (
      action,
      week['supplementShared'] != true,
      week['supplementShared'] == true ? '已恢复各角色单独设置' : '已设为所有角色共用',
    ),
    _ => throw ArgumentError.value(action),
  };
  final updated = await client.dailyLife(
    _weekRequest(week, key, {'enabled': enabled}),
  );
  if (context.mounted && message != null) {
    OndraToast.show(context, message);
  }
  return updated;
}

Future<void> showCurrentLifeDiary(BuildContext context) =>
    _showLifeDiary(context, chatClient);

Future<void> _showLifeDiary(
  BuildContext context,
  ChatClient client, {
  LifeRecord? week,
}) async {
  final binding = foregroundHistory.value;
  final load = week == null ? client.dailyLife({'action': 'week'}) : null;
  await OndraDialog.show<void>(
    context,
    ValueListenableBuilder<Object>(
      valueListenable: foregroundHistory,
      builder: (context, current, _) {
        if (current != binding || !identical(client, chatClient)) {
          return const OndraDialog(
            title: '日记',
            body: '角色已经切换，请重新打开日记。',
            actions: [OndraDialogButton(label: '关闭')],
          );
        }
        if (week != null) return _weekDiary(client, week);
        return FutureBuilder<LifeRecord>(
          future: load,
          builder: (context, snapshot) {
            final data = snapshot.data;
            if (data != null && lifeRecords(data['days']).isNotEmpty) {
              return _weekDiary(client, data);
            }
            return OndraDialog(
              title: '日记',
              body: snapshot.connectionState != ConnectionState.done
                  ? '正在读取本周安排…'
                  : '无法读取本周安排，请确认已选择角色且每日生活正在运行。',
              actions: const [OndraDialogButton(label: '关闭')],
            );
          },
        );
      },
    ),
  );
}

/// 读取当前角色的课表模式。插件本身必须常驻，暂停后仍能编辑日程和查看日记。
class DailyLifeSwitch extends StatelessWidget {
  const DailyLifeSwitch({super.key, required this.onSetup});
  final ValueChanged<String> onSetup;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Object>(
    valueListenable: foregroundHistory,
    builder: (context, binding, _) => _RoleLifeSwitch(
      key: ObjectKey(binding),
      client: chatClient,
      onSetup: onSetup,
    ),
  );
}

class _RoleLifeSwitch extends StatefulWidget {
  const _RoleLifeSwitch({
    super.key,
    required this.client,
    required this.onSetup,
  });

  final ChatClient client;
  final ValueChanged<String> onSetup;

  @override
  State<_RoleLifeSwitch> createState() => _DailyLifeSwitchState();
}

class _DailyLifeSwitchState extends State<_RoleLifeSwitch> {
  LifeRecord? _week;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final week = await widget.client.dailyLife({'action': 'week'});
      if (mounted) setState(() => _week = week);
    } catch (_) {
      if (mounted) setState(() => _week = null);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(bool enabled) async {
    if (_busy) return;
    final week = _week;
    if (week == null) return;
    if (enabled &&
        week['mode'] == 'legacy' &&
        lifeRecords(week['rules']).isEmpty) {
      widget.onSetup(week['personaId'] as String);
      return;
    }
    setState(() => _busy = true);
    try {
      final updated = await widget.client.dailyLife(
        _weekRequest(week, 'enable', {'enabled': enabled}),
      );
      if (mounted) setState(() => _week = updated);
    } catch (error) {
      if (!mounted) return;
      OndraToast.show(
        context,
        '每日生活未切换，${error.toString().replaceFirst('Bad state: ', '')}',
        ok: false,
      );
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_week == null) {
      return _busy
          ? const SizedBox(
              width: 44,
              height: 24,
              child: Center(
                child: SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(strokeWidth: 1.5),
                ),
              ),
            )
          : IconButton(
              tooltip: '未读取到课表，点击重试',
              onPressed: _load,
              icon: const Icon(Icons.refresh, size: 18),
            );
    }
    final enabled = _week!['mode'] == 'enabled';
    return Tooltip(
      message: '控制当前角色是否按周课表生活',
      child: Semantics(
        toggled: enabled,
        child: OndraSwitch(value: enabled, onChanged: _busy ? null : _toggle),
      ),
    );
  }
}

class _WeeklyDiary extends StatefulWidget {
  const _WeeklyDiary({
    required this.client,
    required this.dates,
    required this.initial,
    required this.personaId,
  });
  final ChatClient client;
  final List<String> dates;
  final String initial;
  final String personaId;

  @override
  State<_WeeklyDiary> createState() => _WeeklyDiaryState();
}

class _WeeklyDiaryState extends State<_WeeklyDiary> {
  late String _date = widget.initial;
  late Future<LifeRecord> _entry = _read(_date);
  Future<LifeRecord> _read(String date) => widget.client.dailyLife({
    'action': 'view',
    'date': date,
    'personaId': widget.personaId,
  });

  @override
  Widget build(BuildContext context) {
    final skin = OndraSkin.of(context);
    return OndraDialog(
      title: '日记',
      width: 480,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 5,
            runSpacing: 4,
            children: [
              for (final (index, date) in widget.dates.indexed)
                OndraTag(
                  label: lifeWeekdays[index],
                  selected: date == _date,
                  onTap: () {
                    setState(() {
                      _date = date;
                      _entry = _read(date);
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(_date, style: ondraText(12, color: skin.ink60)),
          const SizedBox(height: 8),
          FutureBuilder<LifeRecord>(
            future: _entry,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) return Text(snapshot.error.toString());
              final data = snapshot.data!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _diarySection(
                    '生活经历',
                    lifeRecords(data['experiences']),
                    (entry) => '${entry['time']}  ${entry['text']}',
                    skin,
                  ),
                  const SizedBox(height: 12),
                  _diarySection(
                    '聊天原文',
                    lifeRecords(data['chats']),
                    (entry) =>
                        '${entry['role'] == 'user' ? '我' : '角色'}  ${entry['text']}',
                    skin,
                  ),
                ],
              );
            },
          ),
        ],
      ),
      actions: const [OndraDialogButton(label: '关闭')],
    );
  }

  Widget _diarySection(
    String title,
    List<LifeRecord> entries,
    String Function(LifeRecord) line,
    OndraSkin skin,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: ondraText(13, weight: 600, color: skin.ink)),
      const SizedBox(height: 4),
      if (entries.isEmpty)
        Text('这天没有记录', style: ondraText(12, color: skin.ink60)),
      for (final entry in entries)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: SelectableText(
            line(entry),
            style: ondraText(13, color: skin.ink),
          ),
        ),
    ],
  );
}
