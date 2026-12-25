import '../../ondra-settings/ui/profile_config.dart';
import '../../contracts/plugin_config_catalog.dart';

// 列表开关与详情表单共用同一套字段命名和迁移规则。
String _camel(String key) =>
    key.replaceAllMapped(RegExp(r'-([a-z])'), (m) => m[1]!.toUpperCase());

String readPluginOption(String id, PluginField field) {
  final key = _camel(field.key);
  return readPluginConfigField(id, key) ??
      (key == field.key ? null : readPluginConfigField(id, field.key)) ??
      '${field.initial}';
}

({bool ok, bool changed, String? error}) savePluginOptions(
  String id,
  Map<String, Object?> edits, {
  bool allowInactive = false,
}) {
  final canonical = <String, Object?>{};
  for (final edit in edits.entries) {
    final key = _camel(edit.key);
    if (key != edit.key) canonical[edit.key] = null;
    canonical[key] = edit.value;
  }
  if (id == 'ondra-rhythm' && canonical['maxMessages'] is int) {
    canonical['enable'] = canonical['maxMessages'] != 1;
  }
  return writePluginConfigFields(id, canonical, allowInactive: allowInactive);
}

int get _configuredLimit {
  final value = readPluginOption('ondra-rhythm', replyMessageLimitField);
  return replyMessageLimitField.options.containsKey(value)
      ? int.parse(value)
      : replyMessageLimitField.initial as int;
}

int get replyMessageLimit =>
    readPluginConfigField('ondra-rhythm', 'enable') == 'false'
    ? 1
    : _configuredLimit;

/// 引导只问是否分条。保留原来的 2–4 条偏好；从「整条」重新开启时，
/// 如果旧上限仍是 1，就恢复聊天设置的默认值。等待和间隔不随此开关改变。
({bool ok, bool changed, String? error}) setReplySplitting(bool enabled) =>
    savePluginOptions('ondra-rhythm', {
      'enable': enabled,
      if (enabled && _configuredLimit == 1)
        replyMessageLimitField.key: replyMessageLimitField.initial,
    });
