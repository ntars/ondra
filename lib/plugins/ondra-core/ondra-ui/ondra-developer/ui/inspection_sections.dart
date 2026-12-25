part of 'inspection_views.dart';

const _axisNames = {
  'pleasure': '愉悦',
  'arousal': '唤醒',
  'dominance': '掌控',
  'mood': '心境',
  'energy': '精力',
  'tension': '紧张',
};

List<Widget> _axes(Map values) => [
  for (final entry in _axisNames.entries)
    if (values[entry.key] case final num value)
      _Readout(entry.value, value.toStringAsFixed(3)),
];

/// Adds detail to the existing status rail. Its status snapshot is shared
/// with the user's view, including the role and file revision checks.
class StatusInspection extends StatelessWidget {
  const StatusInspection({
    super.key,
    required this.snapshot,
    required this.gap,
  });
  final StatusSnapshot? snapshot;
  final double gap;
  @override
  Widget build(BuildContext context) => _ForCurrentChat((client) {
    final role = personaClient.chatPersona;
    final emotion = snapshot?.emotion;
    final latest = client.inspection.turns.firstOrNull;
    return Padding(
      padding: EdgeInsets.only(bottom: gap),
      child: _Fold(
        title: '运行细节',
        hint: '${role.id} · ${client.connected ? '内核已连接' : '内核未连接'}',
        body: (_) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Readout('应用版本', '$ondraVersion+$ondraBuild'),
            _Readout('会话编号', client.sessionId),
            _Readout('聊天归属', client.historyPersonaId),
            _Readout('人设版本', role.version),
            _Readout('人设来源', role.builtIn ? '随包提供' : '本地导入'),
            if (role.traits.isNotEmpty) _Readout('人设标签', role.traits.join('、')),
            if (personaClient.active.id == role.id)
              _Readout('关系设定', personaClient.relation.label),
            if (personaClient.pendingRestart) const _Hint('有待重新加载的人设调整。'),
            if (latest?.last('filter')?['relation'] case final String relation)
              _Readout('最近一轮过滤时的关系', relation),
            ListenableBuilder(
              listenable: kernelStatus,
              builder: (_, _) =>
                  _Readout('状态推送', kernelStatus.available ? '已连接' : '使用本机事件'),
            ),
            if (snapshot case final snap?) ...[
              _Readout('本机会话', '${snap.sessions} 个'),
              _Readout(
                '记忆库占用',
                '${(snap.dbBytes / 1048576).toStringAsFixed(2)} MB',
              ),
              if (snap.note.isEmpty)
                _Fold(
                  title: '本机记忆库',
                  hint: '全部角色 · ${snap.facts} 条事实',
                  embedded: true,
                  body: (_) => Column(
                    children: [
                      _Readout('原始对话记录', snap.raws),
                      _Readout('最近 24 小时新增', snap.rawsLastDay),
                      _Readout('记忆关联', snap.links),
                      _Readout('已沉底或删除', snap.archived),
                    ],
                  ),
                ),
              _Readout(
                '备份',
                '${snap.backupCount} 份 · ${(snap.backupBytes / 1048576).toStringAsFixed(2)} MB',
              ),
              if (snap.bootIssues.isNotEmpty)
                const _Hint('内核装配按最新日志往前约 5 分钟统计，重复记录合并展示，最多列出 6 项。'),
            ],
            if (emotion != null)
              _Fold(
                title: '情绪原始读数',
                hint: _stamp(emotion.at),
                embedded: true,
                body: (_) => Column(
                  children: _axes({
                    'pleasure': emotion.pleasure,
                    'arousal': emotion.arousal,
                    'dominance': emotion.dominance,
                    'mood': emotion.mood,
                    'energy': emotion.energy,
                    'tension': emotion.tension,
                  }),
                ),
              ),
            _LiveReadings(client: client, builder: _runtimeValues),
          ],
        ),
      ),
    );
  });
}

List<Widget> _runtimeValues(Map<String, dynamic> runtime) => [
  _Readout('内核版本', runtime['version']),
  _Readout('Node.js', runtime['node']),
  if (runtime['uptime'] case final int seconds)
    _Readout(
      '内核运行时长',
      '${seconds ~/ 3600} 时 ${seconds ~/ 60 % 60} 分 ${seconds % 60} 秒',
    ),
  if (runtime['memory'] case final num bytes)
    _Readout('内核常驻内存', '${(bytes / 1048576).toStringAsFixed(1)} MB'),
  if (runtime['life'] case final Map life)
    _Group(
      title: '生活与作息',
      children: [
        _Readout('体力', life['energy']),
        if (life['frozen'] == true) const _Hint('当前体力已冻结。'),
        _Readout('累计活动次数', life['activities']),
        _Readout('兴趣数量', life['interests']),
        _Readout('笔记数量', life['notes']),
      ],
    ),
  if (runtime['contact'] case final Map contact)
    _Group(
      title: '主动联系条件',
      children: [
        _Readout('主动闲聊已用 / 预算', '${contact['used']} / ${contact['cap']}'),
        if (contact['base'] != null) _Readout('节律设定的基础额度', contact['base']),
        _Readout('全天发送已用 / 上限', '${contact['dayUsed']} / ${contact['dayCap']}'),
        _Readout('安静时段', '${contact['start']} – ${contact['end']}'),
        _Readout('当前限制', _contactLimits(contact)),
        const _Hint('闲聊预算由内核按当天情况计算。约定提醒另有规则，实际发送还要看节律、角色安排和话题。'),
      ],
    ),
];
String _contactLimits(Map contact) {
  final limits = [
    if (contact['enabled'] == false) '主动联系已关闭',
    if (contact['quiet'] == true) '安静时段',
    if (contact['muted'] == true) '已静音',
    if (contact['paused'] == true) '发送暂停',
    if (contact['retrying'] == true) '等待重试',
    if (contact['remaining'] == 0) '闲聊预算用完',
    if (contact case {'dayUsed': final num used, 'dayCap': final num cap}
        when used >= cap)
      '达到全天上限',
  ];
  return limits.isEmpty ? '未触发上述限制' : limits.join('、');
}

class ModelInspection extends StatelessWidget {
  const ModelInspection({super.key});
  @override
  Widget build(BuildContext context) => _ForCurrentChat((client) {
    final turns = client.inspection.turns.where(
      (turn) => turn.last('request') != null,
    );
    final turn = turns.firstOrNull;
    final latest = turn?.last('request');
    final route = latest == null ? null : turn?.routeFor(latest);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(
          title: '最近模型请求',
          children: [
            if (latest == null)
              const _Hint('本角色还没有采集到模型请求。')
            else ...[
              _Readout('提供方', latest['provider']),
              _Readout('内核请求的模型', latest['model']),
              if (route != null)
                _Readout('网关转发到', route['model'])
              else
                const _Hint('只收到内核请求名称，网关还可能按配置转发。'),
              _Readout('系统提示词', '${latest['systemChars'] ?? '—'} 字'),
              _Readout('可用工具', latest['tools']),
            ],
          ],
        ),
        const SizedBox(height: 12),
        ListenableBuilder(
          listenable: client,
          builder: (_, _) {
            final usage = client.usage;
            return _Group(
              title: '对话用量',
              children: [
                _Readout('累计 tokens', usage.totalTokens),
                _Readout('最近上下文', '${usage.contextTokens} tokens'),
                _Readout(
                  '最近缓存命中',
                  usage.hasCache
                      ? '${(usage.cacheHit * 100).toStringAsFixed(1)}%'
                      : null,
                ),
                _Readout(
                  '最近生成速度',
                  usage.hasSpeed
                      ? '${usage.tps.toStringAsFixed(1)} tokens/s'
                      : null,
                ),
              ],
            );
          },
        ),
        for (final item in turns)
          _Fold(
            embedded: true,
            key: ObjectKey(item.id),
            title: '#${item.number}  ·  ${_time(item.started)}',
            hint: '${item.parts('request').length} 次请求 · ${item.outcome}',
            body: (_) => _TurnBody(item),
          ),
      ],
    );
  });
}

class MemoryInspection extends StatelessWidget {
  const MemoryInspection({super.key});
  @override
  Widget build(BuildContext context) => _ForCurrentChat((client) {
    final turns = client.inspection.turns.where(
      (turn) => turn.last('request')?['memory'] is Map,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Fold(
          title: '记忆召回',
          hint: '查看内核当前配置和近期筛选记录',
          embedded: true,
          body: (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _LiveReadings(
                client: client,
                builder: (data) => _pluginConfig(data, 'memory-recall'),
              ),
              if (turns.isEmpty) const _Hint('尚未收到本角色的记忆筛选记录。'),
              for (final turn in turns)
                _Fold(
                  embedded: true,
                  key: ObjectKey(turn.id),
                  title: '#${turn.number}  ·  ${_time(turn.started)}',
                  hint:
                      '选入回忆 ${turn.last('request')!['memory']['recallItems']} 条',
                  body: (_) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final part in turn.parts('request'))
                        if (part['memory'] case final Map plan) ...[
                          _memoryPlan(plan),
                          if (part['recall'] case final String text
                              when text.isNotEmpty)
                            _textBlock(
                              '请求中的回忆片段',
                              text,
                              turn.reports.indexOf(part),
                            ),
                        ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  });
}

List<Widget> _pluginConfig(Map<String, dynamic> runtime, String section) => [
  if (section == 'filter-chain')
    if (runtime['filter'] case final Map filter)
      _Group(
        title: '回复过滤 · 内核当前配置',
        children: [
          _Readout('回复过滤', filter['enable'] == true ? '开启' : '关闭'),
          _Readout('长度上限', filter['maxChars']),
          _Readout('二次评审', filter['reviewEnabled'] == true ? '开启' : '关闭'),
          if (filter['reviewEnabled'] == true)
            _Readout('评审轮数上限', filter['reviewMaxRounds']),
        ],
      ),
  if (section == 'memory-recall')
    if (runtime['recall'] case final Map recall)
      _Group(
        title: '记忆召回 · 内核当前配置',
        children: [
          if (recall['enable'] != null)
            _Readout('记忆召回', recall['enable'] == true ? '开启' : '关闭'),
          _Readout(
            '自主回忆',
            recall['assistedRecall'] == 'search' ? '仅记忆' : '不补查',
          ),
          _Readout('排序方法', switch (recall['fuse']) {
            'rrf' => '按名次合并（RRF）',
            'weighted' => '加权合并',
            final other => other,
          }),
        ],
      ),
];

class PluginInspection extends StatelessWidget {
  const PluginInspection({super.key, required this.plugin});
  final OndraPluginInfo plugin;

  @override
  Widget build(BuildContext context) => _ForCurrentChat((client) {
    final section = plugin.id.replaceFirst(RegExp('^ondra-'), '');
    final fields = ondraSettingSpecs.where(
      (spec) =>
          ondraSettingTargetsOf(spec.key)
              .any((target) => target.section == section),
    );
    final filters = client.inspection.turns.where(
      (turn) => turn.last('filter') != null,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        const OndraHairline(),
        _Readout('所属层级', plugin.layer),
        if (ondraIsMobile) ...[
          _Readout('插件标识', plugin.id),
          if (plugin.version != '-') _Readout('版本', plugin.version),
          _Readout('插件运行', plugin.runtimeDescription),
          _Readout(
            '插件装载',
            !plugin.profileBacked
                ? '随包声明'
                : plugin.enabled
                ? '已启用'
                : '已关闭',
          ),
          if (plugin.dependencies.isNotEmpty)
            _Readout('依赖服务', plugin.dependencies.join('、')),
        ],
        for (final field in fields) _setting(field),
        if (section == 'filter-chain' && filters.isNotEmpty) ...[
          _Readout('最近执行', _stamp(filters.first.started)),
          _Readout('已采集轮次', filters.length),
          _Readout(
            '要求重新生成',
            filters
                .where((turn) => turn.last('filter')?['regenerate'] == true)
                .length,
          ),
        ],
        if (section == 'filter-chain' || section == 'memory-recall')
          _LiveReadings(
            client: client,
            builder: (data) => _pluginConfig(data, section),
          ),
      ],
    );
  });
}

Widget _setting(OndraSettingSpec field) {
  final value = settingsClient.values[field.key];
  final label = value is bool
      ? value
            ? '开启'
            : '关闭'
      : field.labelOf('$value');
  return _Readout(field.label, '$label · ${_applyLabel(field.key)}');
}

String settingDiagnostic(String key) {
  final targets = ondraSettingTargetsOf(key);
  return [
    key,
    if (targets.isNotEmpty)
      '→ ${targets.map((t) => '${t.section}.${t.key}').join('、')}',
    _applyLabel(key),
  ].join('  ');
}

String _applyLabel(String key) => switch (settingsClient.stateOf(key)) {
  SettingApplyState.applied => '已应用',
  SettingApplyState.applying => '应用中',
  SettingApplyState.error => '未应用',
  SettingApplyState.restartRequired => '待重启',
  SettingApplyState.unverified =>
    ondraSettingTargetsOf(key).isEmpty && ondraSettingIsWired(key)
        ? '本机设置'
        : '未核实内核值',
};
