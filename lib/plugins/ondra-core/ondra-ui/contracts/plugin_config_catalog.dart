enum PluginValueKind {
  toggle,
  integer,
  choice,
  text,
  time,
  url,
  file,
  directory,
  worldbook,
  secret,
}

class PluginField {
  const PluginField(
    this.key,
    this.label,
    this.initial, {
    this.kind = PluginValueKind.text,
    this.min = 0,
    this.max = 100,
    this.options = const {},
    this.extension,
    this.maxLength = 400,
  });

  const PluginField.flag(String key, String label, bool initial)
    : this(key, label, initial, kind: PluginValueKind.toggle);

  const PluginField.number(
    String key,
    String label,
    int initial,
    int min,
    int max,
  ) : this(
        key,
        label,
        initial,
        kind: PluginValueKind.integer,
        min: min,
        max: max,
      );

  const PluginField.time(String key, String label, String initial)
    : this(key, label, initial, kind: PluginValueKind.time);

  const PluginField.choice(
    String key,
    String label,
    Object initial,
    Map<String, String> options,
  ) : this(key, label, initial, kind: PluginValueKind.choice, options: options);

  const PluginField.url(String key, String label, [String initial = ''])
    : this(key, label, initial, kind: PluginValueKind.url);

  const PluginField.secret(String key, String label)
    : this(key, label, '', kind: PluginValueKind.secret);

  final String key;
  final String label;
  final Object initial;
  final PluginValueKind kind;
  final int min;
  final int max;
  final Map<String, String> options;
  final String? extension;
  final int maxLength;

  Object parse(String raw) {
    final value = raw.trim();
    switch (kind) {
      case PluginValueKind.toggle:
        return value == 'true';
      case PluginValueKind.integer:
        final number = int.tryParse(value);
        if (number == null || number < min || number > max) {
          throw FormatException('请填写 $min–$max 之间的整数');
        }
        return number;
      case PluginValueKind.time:
        if (!RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(value)) {
          throw const FormatException('请填写 24 小时制时间，如 23:30');
        }
      case PluginValueKind.url:
        if (value.isEmpty) return value;
        final uri = Uri.tryParse(value);
        if (uri == null ||
            !['http', 'https'].contains(uri.scheme) ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty ||
            uri.hasFragment ||
            uri.hasQuery) {
          throw const FormatException('请填写 HTTP 或 HTTPS 服务地址');
        }
      case PluginValueKind.choice:
        if (!options.containsKey(value)) {
          throw const FormatException('请选择一个可用选项');
        }
        // Numeric choices must remain numbers in the kernel profile.
        if (initial is int) return int.parse(value);
      default:
        break;
    }
    if (value.contains(RegExp(r'[\r\n]')) || value.runes.length > maxLength) {
      throw FormatException('请填写不超过 $maxLength 字的单行内容');
    }
    return value;
  }
}

class PluginConfigSpec {
  const PluginConfigSpec(
    this.title,
    this.fields, {
    this.help,
    this.endpointKey,
    this.toggle,
  });
  final String title;
  final List<PluginField> fields;
  final String? help;
  final String? endpointKey;
  // 功能开关单独显示在列表，不与详情字段或插件装配开关混用。
  final PluginField? toggle;
}

const replyMessageLimitField = PluginField.choice('max-messages', '回复分条上限', 3, {
  '1': '整条',
  '2': '2 条',
  '3': '3 条',
  '4': '4 条',
});

/// Desktop-facing controls. Engine internals and maintenance knobs stay in the profile.
const pluginConfigCatalog = <String, PluginConfigSpec>{
  'ondra-diary': PluginConfigSpec(
    '日记',
    [],
    toggle: PluginField.flag('enable', '记录新的聊天原文', true),
  ),
  'ondra-life-rhythm': PluginConfigSpec('生活作息', [
    PluginField.time('rest-start', '休息开始', '23:30'),
    PluginField.time('rest-end', '休息结束', '07:00'),
    PluginField.number('activity-every-minutes', '活动间隔（分钟）', 45, 10, 180),
  ], toggle: PluginField.flag('enable', '启用生活作息', true)),
  'ondra-rhythm': PluginConfigSpec('聊天节奏', [
    PluginField.choice('reply-wait', '回复等待', 'brief', {
      'immediate': '立即',
      'brief': '稍等 2 秒',
      'patient': '耐心等 5 秒',
    }),
    replyMessageLimitField,
    PluginField.choice('chars-per-second', '消息间隔', 6, {
      '12': '快',
      '6': '适中',
      '3': '慢',
    }),
    PluginField.number('max-chars-per-message', '每条目标字数', 40, 10, 120),
    PluginField.flag('night-enabled', '深夜放慢气泡显示', true),
    PluginField.time('night-start', '深夜开始', '23:00'),
    PluginField.time('night-end', '深夜结束', '06:00'),
  ], help: '等待时连发的消息会一起回复。角色说话时，你也可以继续发消息。'),
  'ondra-persona-vars': PluginConfigSpec('人格变量', [
    PluginField.number('tone-level', '人格浓度', 50, 0, 100),
    PluginField('user-address', '空谷在对话中怎么称呼你', '', maxLength: 12),
  ]),
  'ondra-worldbook': PluginConfigSpec(
    '世界书',
    [
      PluginField(
        'worldbook-file',
        '世界书 JSON',
        'worldbook.json',
        kind: PluginValueKind.worldbook,
      ),
    ],
    help: '选择 JSON 文件后会复制到空谷的用户目录。',
    toggle: PluginField.flag('enable', '启用世界书', true),
  ),
  'magpie-llamacpp': PluginConfigSpec('本地模型', [
    PluginField(
      'modelPath',
      'GGUF 模型文件',
      '',
      kind: PluginValueKind.file,
      extension: '.gguf',
    ),
    PluginField('modelDir', '模型目录', '', kind: PluginValueKind.directory),
  ], help: '指定文件后，插件启动时会尝试加载它。需要已安装且通过校验的 llama-server。'),
  'ondra-emotion': PluginConfigSpec(
    '情绪表达',
    [
      PluginField.choice('express-level', '表达强度', 'subtle', {
        'subtle': '有起伏就表现',
        'open': '明显时才表现',
      }),
      PluginField.flag('breath', '允许呼吸感动作', true),
    ],
    help: '表达强度决定情绪有多明显时，角色才会表现出来。',
    toggle: PluginField.flag('enable', '启用情绪表达', true),
  ),
  'ondra-filter-chain': PluginConfigSpec('回复过滤', [
    PluginField.flag('style-cleanup', '过滤助手和客服套话', false),
    PluginField.flag('strip-parenthetical', '移除第三人称旁白', false),
    PluginField.flag('you-formal', '将「您」改为「你」', false),
    PluginField.flag('emotion-shrink', '根据情绪缩短回复上限', false),
  ], help: '这些修饰默认关闭。移除旁白也会删去较长的括号动作。草稿标记、明确的禁词和回复长度仍单独检查。'),
  'ondra-first-meet': PluginConfigSpec(
    '初次见面',
    [],
    toggle: PluginField.flag('auto-start', '使用初见引导', false),
  ),
  'ondra-oral': PluginConfigSpec(
    '口语塑形',
    [
      PluginField.flag('habit-enabled', '使用口癖', true),
      PluginField.flag('particles-enabled', '使用语气词', true),
      PluginField.flag('incomplete-enabled', '允许未完句', true),
    ],
    help: '口癖取自当前人设已有的口头禅池。',
    toggle: PluginField.flag('desktop-enabled', '在对话中使用口语润饰', false),
  ),
  'ondra-lexicon': PluginConfigSpec(
    '语感学习',
    [
      PluginField.number('window-size', '最多参考多少条消息', 300, 50, 1000),
      PluginField.number('max-age-hours', '只参考最近多少小时的消息', 720, 0, 8760),
    ],
    help: '时间填 0 时只限制消息条数。',
    toggle: PluginField.flag('enable', '参考我的用词和语气', true),
  ),
  'ondra-proactive-gate': PluginConfigSpec(
    '主动联系与免打扰',
    [
      PluginField.time('quiet-start', '免打扰开始', '23:00'),
      PluginField.time('quiet-end', '免打扰结束', '08:00'),
      PluginField.number('idle-minutes', '聊天结束后至少等待（分钟）', 25, 0, 1440),
    ],
    help: '免打扰只限制主动消息，你仍然可以发起聊天。',
    toggle: PluginField.flag('enable', '允许角色主动联系我', true),
  ),
  'ondra-proactive-quota': PluginConfigSpec('主动联系频率', [
    PluginField.choice('profile', '每日上限', 'standard', {
      'slow': '1 次',
      'standard': '3 次',
      'fast': '6 次',
    }),
    PluginField.number('quota-override', '自定义每日上限（0 为跟随档位）', 0, 0, 20),
    PluginField.number('min-interval-minutes', '两次联系至少间隔（分钟）', 90, 0, 1440),
  ], help: '自定义上限优先于档位。实际次数还取决于角色作息和聊天情况。'),
  'ondra-proactive-reason': PluginConfigSpec(
    '主动联系选题',
    [
      PluginField.number('cooldown-hours', '同一话题至少间隔（小时）', 72, 0, 720),
      PluginField.flag('pool-enabled', '没有合适话题时允许使用备用台词', true),
    ],
    help: '关闭后角色仍按生活表活动。到期承诺是否提醒，取决于主动联系总开关和免打扰设置。',
    toggle: PluginField.flag('chat-enabled', '允许角色主动找话题聊天', true),
  ),
  'ondra-memory-extract': PluginConfigSpec('记忆提炼', [
    PluginField.number('max-facts', '每轮最多提炼几条', 8, 1, 64),
    PluginField.number('max-text-chars', '每条记忆最多字数', 200, 20, 2000),
    PluginField.number('max-summary-chars', '每条摘要最多字数', 80, 10, 500),
  ]),
  'ondra-memory-humanlike': PluginConfigSpec(
    '拟人回忆',
    [PluginField.number('ripple-rings', '最多联想几层', 2, 1, 3)],
    help: '层数越多，回忆时可能关联的记忆越多。',
    toggle: PluginField.flag('enable', '允许自然联想和回忆', true),
  ),
  'ondra-memory-prospective': PluginConfigSpec(
    '承诺与待办',
    [
      PluginField.number('remind-ahead-hours', '提前提醒（小时）', 24, 0, 240),
      PluginField.number('expire-grace-days', '宽限结束后保留（天）', 3, 0, 90),
    ],
    help: '这两项决定什么时候进入提醒和过期状态。',
    toggle: PluginField.flag('enable', '跟进承诺与待办', true),
  ),
  'ondra-memory-recall': PluginConfigSpec('记忆召回', [
    PluginField.flag('include-archived', '允许引用已归档记忆', false),
  ]),
  'ondra-tts': PluginConfigSpec(
    '语音合成',
    [
      PluginField.choice('provider', '语音服务', 'auto', {
        'auto': '自动',
        'gpt-sovits': 'GPT-SoVITS',
        'macos-say': 'macOS 系统语音',
        'windows-sapi': 'Windows 系统语音',
        'edge-tts': 'Edge TTS',
      }),
      PluginField('voice', '发音人 ID', ''),
      PluginField.choice('volume', '音量', 'normal', {
        'normal': '正常',
        'low': '较低',
      }),
      PluginField.url('gsv-endpoint', 'GPT-SoVITS 地址', 'http://127.0.0.1:9880'),
      PluginField('gsv-ref-audio', 'GPT-SoVITS 参考音频路径', ''),
      PluginField('gsv-prompt-text', '参考音频原文', ''),
    ],
    help: '应用于语音合成插件。聊天区的系统朗读使用自己的语音通道。',
    toggle: PluginField.flag('enable', '启用语音合成', false),
  ),
  'ondra-asr': PluginConfigSpec(
    '语音识别',
    [
      PluginField.choice('provider', '识别服务', 'local', {
        'local': '本地 Whisper',
        'cloud': '云端',
      }),
      PluginField('model-path', '本地模型文件', '', kind: PluginValueKind.file),
      PluginField.url(
        'cloud-base-url',
        '云端 API 地址',
        'https://api.openai.com/v1',
      ),
      PluginField('cloud-model', '云端模型 ID', 'whisper-1', maxLength: 120),
      PluginField.secret('credential-ref', '云端 API Key'),
    ],
    endpointKey: 'cloud-base-url',
    help: '云端使用仍受空谷的隐私授权控制。',
    toggle: PluginField.flag('enable', '启用语音识别', true),
  ),
  'ondra-vision': PluginConfigSpec(
    '视觉服务',
    [
      PluginField.choice('provider', '视觉服务来源', 'ollama', {
        'ollama': '本地 Ollama',
        'openai': 'OpenAI 兼容',
        'qwen': '通义千问',
      }),
      PluginField.url('base-url', '视觉 API 地址'),
      PluginField('model', '视觉模型 ID', '', maxLength: 120),
      PluginField.secret('credential-ref', '视觉 API Key'),
    ],
    endpointKey: 'base-url',
    help: '应用于视觉服务插件。发给聊天模型的图片仍由当前聊天模型理解。',
    toggle: PluginField.flag('enable', '启用视觉服务插件', false),
  ),
  'bot-qq': PluginConfigSpec(
    'QQ 连接',
    [
      PluginField.url('httpBase', 'OneBot HTTP 地址', 'http://127.0.0.1:5700'),
      PluginField('selfId', '机器人 QQ 号', ''),
      PluginField.secret('accessTokenRef', '访问令牌'),
      PluginField.secret('secretRef', '回调签名密钥'),
    ],
    endpointKey: 'httpBase',
    help: '保存后在该插件行启用，并在 OneBot 配置上报。',
  ),
  'bot-wecom': PluginConfigSpec('企业微信连接', [
    PluginField('corpId', '企业 ID', ''),
    PluginField.number('agentId', '应用 ID', 0, 0, 2147483647),
    PluginField.secret('corpSecretRef', '应用 Secret'),
    PluginField.secret('tokenRef', '回调校验 Token'),
  ], help: '保存后在该插件行启用，并完成企业微信回调配置。'),
  'bot-feishu': PluginConfigSpec('飞书连接', [
    PluginField('appId', 'App ID', ''),
    PluginField.secret('appSecretRef', 'App Secret'),
    PluginField.secret('verificationTokenRef', '事件校验 Token'),
    PluginField.secret('encryptKeyRef', '事件加密密钥'),
    PluginField('webhookPath', '事件回调路径', '/feishu/event'),
  ], help: '保存后在该插件行启用，并完成飞书事件订阅。'),
  'bot-dingtalk': PluginConfigSpec('钉钉连接', [
    PluginField('appKey', 'App Key', ''),
    PluginField.secret('appSecretRef', 'App Secret'),
    PluginField('robotCode', '机器人编码', ''),
    PluginField.secret('aesKeyRef', '回调加密密钥'),
    PluginField('webhookPath', '回调路径', '/dingtalk/event'),
  ], help: '保存后在该插件行启用，并完成钉钉回调配置。'),
  'bot-wechat-claw': PluginConfigSpec(
    '微信桥连接',
    [
      PluginField.url('bridgeBase', '本机桥接地址', 'http://127.0.0.1:8848'),
      PluginField.secret('tokenRef', '桥接令牌'),
    ],
    endpointKey: 'bridgeBase',
    help: '保存后在该插件行启用。微信桥接服务须在本机运行。',
  ),
};
