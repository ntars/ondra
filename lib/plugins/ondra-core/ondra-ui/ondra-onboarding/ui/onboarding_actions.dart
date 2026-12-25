import 'dart:math';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

import '../../../../../app/data_maintenance.dart';
import '../../../../../app/i18n.dart' show t;
import '../../../../../app/keychain.dart';
import '../../../../../app/model_api_connection_stub.dart'
    if (dart.library.io) '../../../../../app/model_api_connection_io.dart';
import '../../../../../app/notifier.dart';
import '../../../../../app/prefs.dart';
import '../../../../../app/runtime_seed.dart';
import '../../contracts/plugin_config_catalog.dart';
import '../../ondra-plugins/ui/profile_plugins.dart';
import '../../ondra-settings/ondra-persona/ui/persona_client.dart';
import '../../contracts/persona_model.dart';
import '../../ondra-settings/ui/maintenance.dart';
import '../../ondra-settings/ui/profile_config.dart';
import '../../ondra-settings/ui/settings_client.dart';
import 'onboarding_model.dart';
import 'onboarding_permission_platform.dart';

/// 初始引导的真实落盘实现。
///
/// 每个步骤只写自己负责的那部分；完成标记仍由 [OnboardingGate] 写入，
/// 所以中途退出不会把「还没配完」误记成「已经引导过」。
class DefaultOnboardingActions implements OnboardingActions {
  const DefaultOnboardingActions({this.seedHome, this.dshHome});

  /// 仅测试与离线工具使用：把种子与模型补丁定向到临时目录。
  final String? seedHome;
  final String? dshHome;

  static const String _channelKey = 'onboarding.channel';
  static const String _stepKey = 'onboarding.step';
  static const String _pendingKey = 'onboarding.pending-apply';
  static const bool _externalAvailable = !kIsWeb;
  static const String _externalUnavailableReason = '浏览器预览不能保存聊天通道凭据，请在桌面端完成接入。';

  @override
  Future<OnboardingDefaults> loadDefaults() async {
    if (!kIsWeb) seedRuntimeProfile(dshHome: seedHome);
    try {
      await personaClient.load();
    } catch (_) {
      // 人设投影读失败不该让引导整页打不开；界面会用默认称谓继续。
    }
    settingsClient.load();

    ModelApiConnection? model;
    try {
      model = ModelApiConnection.load(dshHome);
    } catch (_) {
      model = null;
    }
    var keyConfigured = false;
    if (model != null) {
      try {
        keyConfigured = await Keychain.exists(model.credentialRef);
      } catch (_) {
        keyConfigured = false;
      }
    }

    final channelValues = <String, String>{};
    final secrets = <String>{};
    for (final channel in onboardingChannels) {
      final pluginId = channel.pluginId;
      if (pluginId == null) continue;
      final spec = pluginConfigCatalog[pluginId];
      if (spec == null) continue;
      for (final field in spec.fields) {
        final stored = readPluginConfigField(pluginId, field.key);
        if (field.kind == PluginValueKind.secret) {
          if (stored != null && stored.isNotEmpty) {
            secrets.add('$pluginId.${field.key}');
          }
        } else if (stored != null) {
          channelValues['$pluginId.${field.key}'] = stored;
        }
      }
    }

    final active = personaClient.packs.isEmpty
        ? OndraPersona.unknown
        : personaClient.active;
    final relation = personaClient.relation;
    final tone = int.tryParse(
      readProfileConfigField('persona-vars', 'tone-level') ??
          readPref('onboarding.tone-level'),
    );
    final savedChannel = readPref(_channelKey);
    final channel =
        _externalAvailable || savedChannel == 'local' || savedChannel.isEmpty
        ? savedChannel
        : 'local';
    final savedStep = int.tryParse(readPref(_stepKey)) ?? 0;

    return OnboardingDefaults(
      personaName: active.name,
      personaTagline: active.tagline,
      userAddress:
          readProfileConfigField('persona-vars', 'user-address') ??
          readPref('onboarding.user-address'),
      nickname: readPref('persona.nickname'),
      relationId: relation.id,
      relationLabel: relation.label,
      relationCustom: relation.custom,
      toneLevel: (tone ?? 50).clamp(0, 100),
      replyLength: settingsClient.choice('dialog.replyLength'),
      emotionLevel: settingsClient.choice('emotion.expressLevel'),
      splitMessages: readPluginConfigField('ondra-rhythm', 'enable') != 'false',
      channelId:
          onboardingChannels.any((c) => c.id == channel) && channel.isNotEmpty
          ? channel
          : 'local',
      apiBaseUrl: model?.baseUrl ?? '',
      apiModelId: model?.modelId ?? '',
      apiKeyConfigured: keyConfigured,
      channelValues: channelValues,
      channelSecretsConfigured: secrets,
      initialStep: savedStep.clamp(0, 4),
      externalChannelsAvailable: _externalAvailable,
      externalChannelsUnavailableReason: _externalAvailable
          ? ''
          : _externalUnavailableReason,
    );
  }

  @override
  Future<OnboardingActionResult> saveBasics(OnboardingBasics basics) async {
    final address = basics.userAddress.trim();
    final nickname = basics.nickname.trim();
    if (address.runes.length > 12) {
      return const OnboardingActionResult.failure('称呼最多 12 个字。');
    }
    if (nickname.runes.length > 16) {
      return const OnboardingActionResult.failure('界面昵称最多 16 个字。');
    }
    final choice = PersonaRelation(
      basics.relationId,
      basics.relationCustom.trim(),
    );
    if (!choice.valid) {
      return const OnboardingActionResult.failure('请选择有效的关系类型。');
    }

    writePref('onboarding.user-address', address);
    writePref('persona.nickname', nickname);

    if (kIsWeb) {
      writePref(_stepKey, '1');
      return const OnboardingActionResult.ok('浏览器预览不会写入本机档案；称呼和关系只保存在界面偏好里。');
    }
    final seed = seedRuntimeProfile(dshHome: seedHome);
    if (seed.targetPath == null) {
      writePref(_stepKey, '1');
      return const OnboardingActionResult.ok('本机档案尚未就绪，称呼和关系只保存了界面偏好。');
    }

    final errors = <String>[];
    final addressResult = writeProfileConfigFieldResult(
      'persona-vars',
      'user-address',
      address,
    );
    if (!addressResult.ok) {
      errors.add(addressResult.error ?? '称呼未保存');
    }

    if (personaClient.packs.isNotEmpty) {
      final previous = personaClient.relation;
      if (previous.id != choice.id ||
          (choice.id == 'custom' && previous.custom != choice.custom)) {
        final result = await personaClient.setRelation(
          personaClient.active.id,
          choice,
        );
        if (!result.ok) errors.add(result.message);
      }
    }
    if (errors.isNotEmpty) {
      return OnboardingActionResult.failure(errors.join('；'));
    }
    writePref(_pendingKey, '1');
    writePref(_stepKey, '1');
    return const OnboardingActionResult.ok();
  }

  @override
  Future<OnboardingActionResult> saveDetails(OnboardingDetails details) async {
    writePref('onboarding.tone-level', '${details.toneLevel}');
    writePref('onboarding.reply-length', details.replyLength);
    writePref('onboarding.emotion-level', details.emotionLevel);
    writePref('onboarding.split-messages', '${details.splitMessages}');

    var profileReady = false;
    if (!kIsWeb) {
      final seed = seedRuntimeProfile(dshHome: seedHome);
      profileReady = seed.targetPath != null;
    }

    // 这两项已有设置页的真落点，走 SettingsClient 才能同步内核与偏好。
    final replyOk = await settingsClient.set(
      'dialog.replyLength',
      details.replyLength,
    );
    final emotionOk = await settingsClient.set(
      'emotion.expressLevel',
      details.emotionLevel,
    );
    if (!profileReady) {
      writePref(_stepKey, '2');
      return const OnboardingActionResult.ok(
        kIsWeb ? '浏览器预览不会写入人设档案；浓度和分条回复只保存在界面偏好里。' : '本机档案尚未就绪，人设细节只保存了界面偏好。',
      );
    }

    final errors = <String>[];
    final tone = writeProfileConfigFieldResult(
      'persona-vars',
      'tone-level',
      details.toneLevel,
    );
    if (!tone.ok) errors.add(tone.error ?? '人格浓度未保存');
    final rhythm = writePluginConfigFields('ondra-rhythm', {
      'enable': details.splitMessages,
    });
    if (!rhythm.ok) errors.add(rhythm.error ?? '分条回复设置未保存');
    if (!replyOk) {
      errors.add(settingsClient.errorFor('dialog.replyLength') ?? '回复长度未保存');
    }
    if (!emotionOk) {
      errors.add(settingsClient.errorFor('emotion.expressLevel') ?? '情绪表达未保存');
    }
    if (errors.isNotEmpty) {
      return OnboardingActionResult.failure(errors.join('；'));
    }
    writePref(_pendingKey, '1');
    writePref(_stepKey, '2');
    return const OnboardingActionResult.ok();
  }

  @override
  Future<OnboardingActionResult> selectChannel(String channelId) async {
    if (!onboardingChannels.any((c) => c.id == channelId)) {
      return const OnboardingActionResult.failure('没有找到这个通道。');
    }
    final channel = onboardingChannelById(channelId);
    if (channel.external && !_externalAvailable) {
      return const OnboardingActionResult.failure(_externalUnavailableReason);
    }
    writePref(_channelKey, channel.id);
    if (readPref(_channelKey) != channel.id) {
      return const OnboardingActionResult.failure('通道选择未保存。');
    }
    writePref(_stepKey, '3');
    return const OnboardingActionResult.ok();
  }

  @override
  Future<OnboardingActionResult> saveConnection(
    OnboardingConnection connection,
  ) async {
    final errors = <String>[];
    var note = '';
    _ChannelBackup? channelBackup;

    final channel = onboardingChannelById(connection.channelId);
    if (channel.external) {
      final pluginId = channel.pluginId!;
      final spec = pluginConfigCatalog[pluginId];
      if (spec == null) {
        errors.add(t('没有找到 {name} 的配置说明。', {'name': t(channel.name)}));
      } else if (kIsWeb) {
        errors.add(
          t('浏览器预览不能保存 {name} 通道凭据，请在桌面端完成。', {'name': t(channel.name)}),
        );
      } else {
        final seed = seedRuntimeProfile(dshHome: seedHome);
        if (seed.targetPath == null) {
          errors.add(
            t('本机内核配置尚未就绪，暂时不能保存 {name} 通道凭据。', {'name': t(channel.name)}),
          );
        } else if (!_hasChannelConfig(spec, connection)) {
          note = t('通道选择已保存；还没有填写 {name} 凭据，可稍后在设置里补全。', {
            'name': t(channel.name),
          });
        } else {
          final outcome = await _saveChannelConfig(
            pluginId: pluginId,
            spec: spec,
            connection: connection,
          );
          if (!outcome.result.ok) {
            errors.add(
              outcome.result.message ??
                  t('{name} 通道未保存', {'name': t(channel.name)}),
            );
          } else {
            channelBackup = outcome.backup;
            note = t('{name} 通道已保存，重启内核后生效。', {'name': t(channel.name)});
          }
        }
      }
    }
    if (errors.isNotEmpty) {
      return OnboardingActionResult.failure(errors.join('；'));
    }

    // 模型配置放在通道之后：任何一步失败都能回滚通道；模型自身的保存
    // 已经对钥匙串与替换文件做失败恢复，不会留下半份模型。
    var savedBase = '';
    var savedModel = '';
    if (connection.modelMode == 'custom') {
      try {
        final source = ModelApiConnection(
          connection.baseUrl,
          connection.modelId,
        );
        await source.save(connection.apiKey, dshHome: dshHome);
        savedBase = source.baseUrl;
        savedModel = source.modelId;
      } on FormatException catch (error) {
        errors.add(error.message);
      } catch (error) {
        errors.add(t('模型 API 未保存：{error}', {'error': error}));
      }
    } else if (connection.modelMode == 'auto') {
      if (!kIsWeb) {
        try {
          // 不管旧文件是否还能解析，选「自动来源」都意味着退回随包路由；
          // 直接删除自定义覆盖，避免坏文件把用户卡在这一步。
          ModelApiConnection.useAutomatic(dshHome);
        } catch (error) {
          errors.add(t('未能恢复自动模型来源：{error}', {'error': error}));
        }
      }
    } else {
      errors.add('未知的模型 API 来源。');
    }

    if (errors.isNotEmpty) {
      if (channelBackup != null) {
        final rollbackError = await channelBackup.restore();
        if (rollbackError != null) {
          errors.add(t('通道配置回滚失败：{error}', {'error': rollbackError}));
        }
      }
      return OnboardingActionResult.failure(errors.join('；'));
    }

    writePref('onboarding.model-mode', connection.modelMode);
    if (savedBase.isNotEmpty) writePref('onboarding.api-base', savedBase);
    if (savedModel.isNotEmpty) writePref('onboarding.api-model', savedModel);
    writePref(_channelKey, channel.id);
    writePref(_stepKey, '4');
    if (!kIsWeb) writePref(_pendingKey, '1');

    final refreshNote = await _refreshKernel();
    if (refreshNote != null) {
      note = note.isEmpty ? refreshNote : '$note；$refreshNote';
    }
    return OnboardingActionResult.ok(note.isEmpty ? null : note.trim());
  }

  bool _hasChannelConfig(
    PluginConfigSpec spec,
    OnboardingConnection connection,
  ) {
    for (final field in spec.fields) {
      if (field.kind == PluginValueKind.secret) {
        if ((connection.channelSecrets[field.key] ?? '').trim().isNotEmpty) {
          return true;
        }
        continue;
      }
      final value = connection.channelValues[field.key];
      if (value != null && value.trim() != '${field.initial}') return true;
    }
    return false;
  }

  Future<_ChannelSaveOutcome> _saveChannelConfig({
    required String pluginId,
    required PluginConfigSpec spec,
    required OnboardingConnection connection,
  }) async {
    final edits = <String, Object?>{};
    final credentials = <String, String>{};
    try {
      for (final field in spec.fields) {
        if (field.kind == PluginValueKind.secret) {
          final secret = (connection.channelSecrets[field.key] ?? '').trim();
          if (secret.isEmpty) continue;
          final random = Random.secure();
          final suffix = List.generate(
            18,
            (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join().toUpperCase();
          final ref = 'ONDRA_PLUGIN_$suffix';
          credentials[ref] = secret;
          edits[field.key] = ref;
          if (field.key.endsWith('Ref')) {
            edits[field.key.substring(0, field.key.length - 3)] = null;
          }
          continue;
        }
        final raw = connection.channelValues[field.key] ?? '${field.initial}';
        try {
          edits[field.key] = field.parse(raw);
        } on FormatException catch (error) {
          throw FormatException('${field.label}：${error.message}');
        }
      }
    } on FormatException catch (error) {
      return _ChannelSaveOutcome.failed(error.message);
    }

    bool? previousEnabled;
    try {
      for (final entry in await readProfilePlugins()) {
        if (entry.id == pluginId) {
          previousEnabled = entry.enabled;
          break;
        }
      }
    } catch (error) {
      return _ChannelSaveOutcome.failed(
        t('无法读取通道的启用状态：{error}', {'error': error}),
      );
    }

    // 回滚要恢复的是「写之前的字段值」，不是默认值。先按字段类型读回，
    // 后续模型保存失败或启用失败时原样写回。
    final previousFields = <String, Object?>{};
    for (final key in edits.keys) {
      final raw = readPluginConfigField(pluginId, key);
      if (raw == null) {
        previousFields[key] = null;
        continue;
      }
      PluginField? field;
      for (final candidate in spec.fields) {
        if (candidate.key == key) {
          field = candidate;
          break;
        }
      }
      if (field == null) {
        previousFields[key] = raw;
      } else {
        try {
          previousFields[key] = field.parse(raw);
        } on FormatException {
          previousFields[key] = raw;
        }
      }
    }

    final written = <String>[];

    for (final entry in credentials.entries) {
      final result = await Keychain.write(entry.key, entry.value);
      if (!result.ok) {
        for (final ref in written) {
          await Keychain.erase(ref);
        }
        return _ChannelSaveOutcome.failed(result.message);
      }
      written.add(entry.key);
    }

    final backup = _ChannelBackup(
      pluginId: pluginId,
      previousFields: previousFields,
      previousEnabled: previousEnabled,
      writtenRefs: written,
    );

    final result = writePluginConfigFields(
      pluginId,
      edits,
      allowInactive: true,
    );
    if (!result.ok) {
      final rollbackError = await backup.restore();
      return _ChannelSaveOutcome.failed(
        rollbackError == null
            ? (result.error ?? t('通道配置未保存'))
            : t('{message}；回滚失败：{error}', {
                'message': result.error ?? t('通道配置未保存'),
                'error': rollbackError,
              }),
      );
    }
    final enabled = await updateProfilePluginEnabled(pluginId, true);
    if (!enabled.ok) {
      final rollbackError = await backup.restore();
      final message = t('通道配置已保存，但未能启用：{error}', {
        'error': enabled.error ?? pluginId,
      });
      return _ChannelSaveOutcome.failed(
        rollbackError == null
            ? message
            : t('{message}；回滚失败：{error}', {
                'message': message,
                'error': rollbackError,
              }),
      );
    }
    return _ChannelSaveOutcome.ok(backup);
  }

  Future<String?> _refreshKernel() async {
    writePref(_pendingKey, '0');
    if (kIsWeb) return '浏览器预览不会连接内核；桌面端启动后会应用这些设置。';
    if (dataMaintenance.locked ||
        dataMaintenance.pause == null ||
        dataMaintenance.resume == null) {
      return '设置已保存，将在下次重连或重启后生效。';
    }
    try {
      await dataMaintenance.run(() async {}, refresh: true);
      return null;
    } catch (error) {
      return t('设置已保存，但内核重连失败：{error}', {'error': error});
    }
  }

  @override
  Future<List<OnboardingPermissionInfo>> loadPermissions() async {
    final maintenance = OndraMaintenance(
      dataIsOffline: () => dataMaintenance.offline,
    );
    final raw = await maintenance.permissions();
    final out = <OnboardingPermissionInfo>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      final id = switch (item.name) {
        final n when n.contains('文件') => 'files',
        final n when n.contains('内核') => 'kernel',
        final n when n.contains('屏幕') => 'screen',
        final n when n.contains('通知') => 'notifications',
        final n when n.contains('浏览器') => 'browser',
        _ => 'permission-$i',
      };
      final granted = item.granted;
      final required = id == 'files' || id == 'kernel';
      String? action;
      if (granted != true) {
        if (id == 'screen' && onboardingPermissionSettingsSupported('screen')) {
          action = '打开设置';
        } else if (id == 'notifications') {
          // 已经明确被关闭，或平台（Windows）没有运行时申请弹窗时，
          // 直接去系统设置；其余情况才发一次申请/测试通知。
          if ((granted == false ||
                  defaultTargetPlatform == TargetPlatform.windows) &&
              onboardingPermissionSettingsSupported('notifications')) {
            action = '打开设置';
          } else if (Notifier.supported) {
            action = '申请';
          } else if (onboardingPermissionSettingsSupported('notifications')) {
            action = '打开设置';
          }
        } else if (required) {
          action = '重新检查';
        }
      }
      out.add(
        OnboardingPermissionInfo(
          id: id,
          name: item.name,
          detail: item.detail,
          granted: granted,
          requiredPermission: required,
          actionLabel: action,
        ),
      );
    }
    return out;
  }

  @override
  Future<OnboardingActionResult> handlePermission(
    String id, {
    String? actionLabel,
  }) async {
    switch (id) {
      case 'files':
      case 'kernel':
        return const OnboardingActionResult.ok('已重新检查。');
      case 'screen':
        if (!onboardingPermissionSettingsSupported('screen')) {
          return const OnboardingActionResult.failure(
            '这台系统没有可直接打开的系统设置，请在系统设置里手动开启屏幕录制。',
          );
        }
        final opened = await openOnboardingPermissionSettings('screen');
        return opened
            ? const OnboardingActionResult.ok('已打开系统设置；授权后回到这里重新检查。')
            : const OnboardingActionResult.failure('没能打开系统设置，请手动前往系统权限页面。');
      case 'notifications':
        final wantsSettings =
            actionLabel == '打开设置' &&
            onboardingPermissionSettingsSupported('notifications');
        if (wantsSettings) {
          final opened = await openOnboardingPermissionSettings(
            'notifications',
          );
          return opened
              ? const OnboardingActionResult.ok('已打开系统通知设置；允许后回到这里，再点重新检查。')
              : const OnboardingActionResult.failure(
                  '没能打开系统通知设置，请手动在系统设置里允许通知。',
                );
        }
        if (!Notifier.supported) {
          if (onboardingPermissionSettingsSupported('notifications')) {
            final opened = await openOnboardingPermissionSettings(
              'notifications',
            );
            return opened
                ? const OnboardingActionResult.ok('已打开系统通知设置；允许后回到这里，再点重新检查。')
                : const OnboardingActionResult.failure('当前平台没有接入系统通知。');
          }
          return const OnboardingActionResult.failure('当前平台没有接入系统通知。');
        }
        final shown = await Notifier.tryShow(
          title: '空谷',
          body: '通知权限已就绪，之后会用这里提醒你。',
          sound: false,
        );
        return shown
            ? const OnboardingActionResult.ok(
                '已发送测试通知；如果没有出现，请点重新检查或到系统通知设置里允许空谷。',
              )
            : OnboardingActionResult.failure(
                Notifier.lastError ?? '系统没有接受通知请求。',
              );
      default:
        return const OnboardingActionResult.ok();
    }
  }

  @override
  Future<OnboardingActionResult> complete({
    required bool permissionsAccepted,
  }) async {
    writePref('onboarding.permission-consent', permissionsAccepted ? '1' : '0');
    if (readPref('onboarding.permission-consent') !=
        (permissionsAccepted ? '1' : '0')) {
      return const OnboardingActionResult.failure('权限选择未保存。');
    }
    // 跳过时可能只完成到人设步骤；此前保存的浓度/分条回复要在这里补一次
    // 内核刷新，否则它们会停在文件里等到下次重启才生效。
    String? note;
    if (readPref(_pendingKey) == '1') {
      note = await _refreshKernel();
    }
    writePref(_stepKey, '0');
    return OnboardingActionResult.ok(note);
  }
}

class _ChannelSaveOutcome {
  _ChannelSaveOutcome.ok(this.backup)
    : result = const OnboardingActionResult.ok();

  _ChannelSaveOutcome.failed(String message)
    : result = OnboardingActionResult.failure(message),
      backup = null;

  final OnboardingActionResult result;
  final _ChannelBackup? backup;
}

class _ChannelBackup {
  _ChannelBackup({
    required this.pluginId,
    required this.previousFields,
    required this.previousEnabled,
    required this.writtenRefs,
  });

  final String pluginId;
  final Map<String, Object?> previousFields;
  final bool? previousEnabled;
  final List<String> writtenRefs;

  /// 撤销这一次通道写入：删掉新钥匙串引用、把字段写回旧值、恢复启用状态。
  /// 返回 null 表示完整回滚，否则是回滚中遇到的错误。
  Future<String?> restore() async {
    final errors = <String>[];
    for (final ref in writtenRefs) {
      final erased = await Keychain.erase(ref);
      if (!erased) {
        errors.add(t('未能删除临时凭据 {ref}', {'ref': ref}));
      }
    }
    if (previousFields.isNotEmpty) {
      final restored = writePluginConfigFields(
        pluginId,
        previousFields,
        allowInactive: true,
      );
      if (!restored.ok) errors.add(restored.error ?? '配置字段回滚失败');
    }
    if (previousEnabled != true) {
      final disabled = await updateProfilePluginEnabled(pluginId, false);
      if (!disabled.ok) errors.add(disabled.error ?? '启用状态回滚失败');
    }
    return errors.isEmpty ? null : errors.join('；');
  }
}

/// 给界面用的全局默认动作。
OnboardingActions get defaultOnboardingActions =>
    const DefaultOnboardingActions();
