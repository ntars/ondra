import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../app/avatar.dart';
import '../../../../../design/glyph.dart';
import '../../../../../design/primitives.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../../../../app/i18n.dart' show t;
import '../../../../../app/model_api_probe.dart';
import '../../contracts/plugin_config_catalog.dart';
import '../../contracts/persona_model.dart';
import 'onboarding_actions.dart';
import 'onboarding_model.dart';

const List<String> _stepTitles = ['认识彼此', '人设细节', '接入通道', '连接 API', '权限与开始'];

const List<String> _stepSubtitles = [
  '先定下怎么称呼，以及她的样子。',
  '调整说话浓度、回复长度与情绪，之后可改。',
  '选择聊天入口：本机应用或外部通道。',
  '选择模型来源；通道凭据也可以在这里填写。',
  '检查本机权限，需要的现在处理，其余稍后也可。',
];

/// 五步初始引导。
///
/// 每一步的「下一步」就是保存边界：配置在进入下一步前已经落盘，最后一步
/// 才写 `onboardingDone`。这样中途退出不会把未完成的配置记成已完成。
class OnboardingWizard extends StatefulWidget {
  const OnboardingWizard({super.key, required this.onDone, this.actions});

  final VoidCallback onDone;

  /// 测试注入；生产环境走真实文件系统与内核配置。
  final OnboardingActions? actions;

  @override
  State<OnboardingWizard> createState() => _OnboardingWizardState();
}

class _OnboardingWizardState extends State<OnboardingWizard> {
  late final OnboardingActions _actions =
      widget.actions ?? defaultOnboardingActions;

  int _step = 0;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _notice;

  OnboardingDefaults _defaults = const OnboardingDefaults();

  final _address = TextEditingController();
  final _nickname = TextEditingController();
  final _relationCustom = TextEditingController();
  final _baseUrl = TextEditingController();
  final _modelId = TextEditingController();
  final _apiKey = TextEditingController();
  final Map<String, TextEditingController> _channelControllers = {};

  String _relationId = 'skill';
  int _tone = 50;
  String _replyLength = '1';
  String _emotion = 'subtle';
  bool _splitMessages = true;
  String _channelId = 'local';
  String _modelMode = 'auto';
  bool _permissionConsent = true;

  List<OnboardingPermissionInfo> _permissions = const [];
  bool _permissionsLoading = false;
  String? _permissionError;
  String? _permissionBusy;
  bool _probing = false;
  String? _probeMessage;
  bool? _probeOk;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDefaults());
  }

  @override
  void dispose() {
    _address.dispose();
    _nickname.dispose();
    _relationCustom.dispose();
    _baseUrl.dispose();
    _modelId.dispose();
    _apiKey.dispose();
    for (final controller in _channelControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String _channelControllerKey(String pluginId, String fieldKey) =>
      '$pluginId.$fieldKey';

  Future<void> _loadDefaults() async {
    try {
      final defaults = await _actions.loadDefaults();
      if (!mounted) return;
      final controllers = <String, TextEditingController>{};
      for (final channel in onboardingChannels) {
        final pluginId = channel.pluginId;
        if (pluginId == null) continue;
        final spec = pluginConfigCatalog[pluginId];
        if (spec == null) continue;
        for (final field in spec.fields) {
          if (field.kind == PluginValueKind.secret) continue;
          final key = _channelControllerKey(pluginId, field.key);
          controllers[key] = TextEditingController(
            text: defaults.channelValues[key] ?? '${field.initial}',
          );
        }
      }
      setState(() {
        _defaults = defaults;
        _address.text = defaults.userAddress;
        _nickname.text = defaults.nickname;
        _relationCustom.text = defaults.relationCustom;
        _relationId = defaults.relationId;
        _tone = defaults.toneLevel.clamp(0, 100);
        _replyLength = defaults.replyLength;
        _emotion = defaults.emotionLevel;
        _splitMessages = defaults.splitMessages;
        _channelId = defaults.channelId;
        _modelMode = defaults.apiBaseUrl.isEmpty ? 'auto' : 'custom';
        _baseUrl.text = defaults.apiBaseUrl;
        _modelId.text = defaults.apiModelId;
        _channelControllers.addAll(controllers);
        final savedStep = defaults.initialStep;
        _step = savedStep < 0 ? 0 : (savedStep > 4 ? 4 : savedStep);
        _loading = false;
      });
      if (_step == 4) unawaited(_loadPermissions());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = t('读取现有配置失败：{error}', {'error': error});
      });
    }
  }

  Future<void> _loadPermissions() async {
    if (!mounted) return;
    setState(() {
      _permissionsLoading = true;
      _permissionError = null;
    });
    try {
      final list = await _actions.loadPermissions();
      if (!mounted) return;
      setState(() {
        _permissions = list;
        _permissionsLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _permissionsLoading = false;
        _permissionError = t('读取权限状态失败：{error}', {'error': error});
      });
    }
  }

  void _setError(String? message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _notice = null;
    });
  }

  void _resetProbe() {
    if (_probeMessage == null && !_probing) return;
    if (!mounted) return;
    setState(() {
      _probeMessage = null;
      _probeOk = null;
      _probing = false;
    });
  }

  Future<void> _pickAvatar() async {
    if (!avatarStore.pickerSupported) return;
    final changed = await avatarStore.pick(context);
    if (!mounted) return;
    if (changed) setState(() => _error = null);
  }

  void _resetAvatar() {
    avatarStore.reset();
    if (mounted) setState(() => _error = null);
  }

  List<MapEntry<String, String>> _relationOptions() {
    final entries = <MapEntry<String, String>>[
      for (final entry in PersonaRelation.choices.entries) entry,
    ];
    if (_defaults.relationId.isNotEmpty &&
        _defaults.relationId != 'custom' &&
        !PersonaRelation.choices.containsKey(_defaults.relationId)) {
      entries.insert(
        0,
        MapEntry(_defaults.relationId, _defaults.relationLabel),
      );
    }
    return entries;
  }

  String _toneLabel(int value) {
    if (value < 20) return '很克制';
    if (value < 40) return '偏克制';
    if (value <= 60) return '自然';
    if (value <= 80) return '偏热情';
    return '热情';
  }

  String _toneDescription(int value) {
    if (value < 20) return '只留最核心的语气，修饰压到最低。';
    if (value < 40) return '少一点修饰，让她更安静。';
    if (value <= 60) return '保持人设原本的说法，不偏冷也不偏热。';
    if (value <= 80) return '多一点情绪和话尾，回应会更鲜活。';
    return '把她的鲜活感拉满，适合想要更热烈陪伴的时候。';
  }

  void _changeChannel(String id) {
    final channel = onboardingChannelById(id);
    if (channel.external && !_defaults.externalChannelsAvailable) return;
    setState(() {
      _channelId = id;
      _error = null;
      _notice = null;
      _probeMessage = null;
      _probeOk = null;
    });
  }

  Map<String, String> _channelValues(OnboardingChannel channel) {
    final pluginId = channel.pluginId;
    if (pluginId == null) return const {};
    final spec = pluginConfigCatalog[pluginId];
    if (spec == null) return const {};
    final out = <String, String>{};
    for (final field in spec.fields) {
      if (field.kind == PluginValueKind.secret) continue;
      final controller =
          _channelControllers[_channelControllerKey(pluginId, field.key)];
      if (controller != null) out[field.key] = controller.text;
    }
    return out;
  }

  Map<String, String> _channelSecrets(OnboardingChannel channel) {
    final pluginId = channel.pluginId;
    if (pluginId == null) return const {};
    final spec = pluginConfigCatalog[pluginId];
    if (spec == null) return const {};
    final out = <String, String>{};
    for (final field in spec.fields) {
      if (field.kind != PluginValueKind.secret) continue;
      final controller =
          _channelControllers[_channelControllerKey(pluginId, field.key)];
      final value = controller?.text.trim() ?? '';
      if (value.isNotEmpty) out[field.key] = value;
    }
    return out;
  }

  bool _validateConnection() {
    if (_modelMode != 'custom') return true;
    final base = _baseUrl.text.trim();
    final model = _modelId.text.trim();
    final uri = Uri.tryParse(base);
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      _setError('请填写完整的 HTTP 或 HTTPS API 基础地址。');
      return false;
    }
    if (model.isEmpty) {
      _setError('请填写服务商提供的模型 ID。');
      return false;
    }
    final baseChanged =
        base.replaceFirst(RegExp(r'/+$'), '') !=
        _defaults.apiBaseUrl.replaceFirst(RegExp(r'/+$'), '');
    if (_apiKey.text.trim().isEmpty &&
        (!_defaults.apiKeyConfigured || baseChanged)) {
      _setError('请填写 API Key，或选择上方的「自动来源」。');
      return false;
    }
    return true;
  }

  String _normalizedBase(String value) =>
      value.trim().replaceFirst(RegExp(r'/+$'), '');

  Future<void> _probeConnection() async {
    if (_probing) return;
    String baseUrl;
    String modelId;
    var apiKey = '';
    if (_modelMode == 'auto') {
      baseUrl = ondraLocalGatewayBaseUrl;
      modelId = ondraLocalGatewayModel;
    } else {
      if (!_validateConnection()) return;
      baseUrl = _baseUrl.text.trim();
      modelId = _modelId.text.trim();
      apiKey = _apiKey.text.trim();
      if (apiKey.isEmpty &&
          _defaults.apiKeyConfigured &&
          _normalizedBase(baseUrl) == _normalizedBase(_defaults.apiBaseUrl)) {
        apiKey =
            await savedModelApiKey(baseUrl: baseUrl, modelId: modelId) ?? '';
      }
    }
    if (!mounted) return;
    setState(() {
      _probing = true;
      _probeMessage = null;
      _probeOk = null;
      _error = null;
      _notice = null;
    });
    ModelApiProbeResult result;
    try {
      result = await modelApiProbe(
        baseUrl: baseUrl,
        modelId: modelId,
        apiKey: apiKey,
      );
    } on Object catch (error) {
      result = ModelApiProbeResult(
        ok: false,
        message: t('连接测试失败：{error}', {'error': error}),
      );
    }
    if (!mounted) return;
    setState(() {
      _probing = false;
      _probeOk = result.ok;
      _probeMessage = result.latency == null
          ? result.message
          : '${result.message}（${result.latency!.inMilliseconds} ms）';
    });
  }

  Future<void> _next() async {
    if (_busy) return;
    if (_step == 3 && !_validateConnection()) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      OnboardingActionResult result;
      switch (_step) {
        case 0:
          result = await _actions.saveBasics(
            OnboardingBasics(
              userAddress: _address.text.trim(),
              nickname: _nickname.text.trim(),
              relationId: _relationId,
              relationCustom: _relationCustom.text.trim(),
            ),
          );
        case 1:
          result = await _actions.saveDetails(
            OnboardingDetails(
              toneLevel: _tone,
              replyLength: _replyLength,
              emotionLevel: _emotion,
              splitMessages: _splitMessages,
            ),
          );
        case 2:
          result = await _actions.selectChannel(_channelId);
        case 3:
          final channel = onboardingChannelById(_channelId);
          result = await _actions.saveConnection(
            OnboardingConnection(
              channelId: _channelId,
              modelMode: _modelMode,
              baseUrl: _baseUrl.text.trim(),
              modelId: _modelId.text.trim(),
              apiKey: _apiKey.text,
              channelValues: _channelValues(channel),
              channelSecrets: _channelSecrets(channel),
            ),
          );
        default:
          result = await _actions.complete(
            permissionsAccepted: _permissionConsent,
          );
      }
      if (!mounted) return;
      if (!result.ok) {
        setState(() {
          _error = result.message ?? '这一步没有保存成功，请再试一次。';
          _busy = false;
        });
        return;
      }

      if (_step == 4) {
        setState(() => _busy = false);
        widget.onDone();
        return;
      }

      setState(() {
        _step += 1;
        _busy = false;
        _notice = result.message;
      });
      if (_step == 4) unawaited(_loadPermissions());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = t('保存失败：{error}', {'error': error});
      });
    }
  }

  void _back() {
    if (_busy || _step == 0) return;
    setState(() {
      _step -= 1;
      _error = null;
      _notice = null;
      _probeMessage = null;
      _probeOk = null;
    });
  }

  Future<void> _skip() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _actions.complete(permissionsAccepted: false);
    } catch (_) {
      // 跳过是退出动作；即使记录权限偏好失败，也不能把用户困在引导里。
    }
    if (!mounted) return;
    widget.onDone();
  }

  Future<void> _handlePermission(String id, String? actionLabel) async {
    if (_permissionBusy != null) return;
    setState(() {
      _permissionBusy = id;
      _permissionError = null;
    });
    OnboardingActionResult result;
    try {
      result = await _actions.handlePermission(id, actionLabel: actionLabel);
    } catch (error) {
      result = OnboardingActionResult.failure(
        t('操作失败：{error}', {'error': error}),
      );
    }
    if (!mounted) return;
    await _loadPermissions();
    if (!mounted) return;
    setState(() {
      _permissionBusy = null;
      if (result.ok) {
        _permissionError = null;
        _notice = result.message;
      } else {
        _permissionError = result.message;
        _notice = null;
      }
    });
  }

  bool get _requiredPermissionsReady => _permissions
      .where((p) => p.requiredPermission)
      .every((p) => p.granted == true);

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        final width = compact
            ? math.min(
                constraints.maxWidth,
                math.max(280.0, constraints.maxWidth - 24),
              )
            : math.min(720.0, constraints.maxWidth - 48);
        final height = math.min(
          632.0,
          math.max(200.0, constraints.maxHeight - (compact ? 24 : 56)),
        );
        return ColoredBox(
          color: Colors.black.withValues(alpha: 0.45),
          child: Center(
            child: Container(
              width: width,
              height: height,
              clipBehavior: Clip.antiAlias,
              // 与 OndraDialog 同一套中性投影；不再叠最外层描边，
              // 里面的输入框 / 选项卡 / 提示条各有一层，套三层框会发脏。
              decoration: BoxDecoration(
                color: s.surface,
                borderRadius: BorderRadius.circular(OndraRadius.modal),
                boxShadow: OndraShadows.modal,
              ),
              child: _loading
                  ? Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: s.ink45,
                        ),
                      ),
                    )
                  : compact
                  ? _compactBody(s)
                  : _desktopBody(s),
            ),
          ),
        );
      },
    );
  }

  Widget _compactBody(OndraSkin s) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Row(
            children: [
              const OndraAvatar(size: 26),
              const SizedBox(width: 8),
              Text(
                '初次设置',
                style: ondraText(
                  OndraType.control,
                  weight: OndraWeight.strong,
                  color: s.ink,
                  height: 20 / 14,
                ),
              ),
              const Spacer(),
              Text(
                '${_step + 1} / ${_stepTitles.length}',
                style: ondraText(
                  OndraType.meta,
                  color: s.ink45,
                  height: 17 / 12,
                ),
              ),
              const SizedBox(width: 10),
              _TextLink(label: '跳过', onTap: _busy ? null : _skip),
            ],
          ),
        ),
        _ProgressLine(step: _step, total: _stepTitles.length),
        Expanded(child: _contentPane(s, compact: true)),
      ],
    );
  }

  Widget _desktopBody(OndraSkin s) {
    return Row(
      children: [
        Container(
          width: 204,
          color: s.shell,
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const OndraAvatar(size: 28),
                  const SizedBox(width: 9),
                  Text(
                    '初次设置',
                    style: ondraText(
                      OndraType.control,
                      weight: OndraWeight.strong,
                      color: s.ink,
                      height: 20 / 14,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                '把空谷调成你喜欢的样子',
                style: ondraText(
                  OndraType.meta,
                  color: s.ink45,
                  height: 17 / 12,
                ),
              ),
              const SizedBox(height: 26),
              for (var i = 0; i < _stepTitles.length; i++) ...[
                _RailStep(
                  index: i,
                  label: _stepTitles[i],
                  active: i == _step,
                  done: i < _step,
                ),
                if (i != _stepTitles.length - 1)
                  Padding(
                    padding: const EdgeInsets.only(left: 9.5),
                    child: Container(width: 1, height: 14, color: s.lineSoft),
                  ),
              ],
              const Spacer(),
              Text(
                '${_step + 1} / ${_stepTitles.length}',
                style: ondraText(
                  OndraType.meta,
                  weight: OndraWeight.control,
                  color: s.ink45,
                  height: 17 / 12,
                ),
              ),
              const SizedBox(height: 8),
              _ProgressLine(step: _step, total: _stepTitles.length),
              const SizedBox(height: 16),
              _TextLink(label: '跳过引导', onTap: _busy ? null : _skip),
            ],
          ),
        ),
        Expanded(child: _contentPane(s, compact: false)),
      ],
    );
  }

  Widget _contentPane(OndraSkin s, {required bool compact}) {
    final horizontal = compact ? 16.0 : 28.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            horizontal,
            compact ? 18 : 26,
            horizontal,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _stepTitles[_step],
                style: ondraText(
                  OndraType.pageTitle,
                  weight: OndraWeight.strong,
                  color: s.ink,
                  height: 28 / 20,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _stepSubtitles[_step],
                style: ondraText(
                  OndraType.meta,
                  color: s.ink60,
                  height: 18 / 12,
                ),
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 0),
            child: _InlineBanner(message: _error!, error: true),
          ),
        if (_notice != null && _notice!.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 0),
            child: _InlineBanner(message: _notice!),
          ),
        Expanded(
          child: SingleChildScrollView(
            key: ValueKey(_step),
            padding: EdgeInsets.fromLTRB(horizontal, 22, horizontal, 20),
            child: _stepBody(s, compact),
          ),
        ),
        OndraHairline(color: s.lineFaint),
        Padding(
          padding: EdgeInsets.fromLTRB(
            horizontal,
            compact ? 12 : 16,
            horizontal,
            compact ? 14 : 18,
          ),
          child: Row(
            children: [
              if (_step > 0)
                _WizardButton(label: '上一步', onTap: _busy ? null : _back),
              const Spacer(),
              if (_step == 4 && _permissionsLoading)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: s.ink45,
                    ),
                  ),
                ),
              _WizardButton(
                label: _primaryLabel,
                primary: true,
                onTap:
                    _busy ||
                        (_step == 4 &&
                            (_permissionsLoading || !_requiredPermissionsReady))
                    ? null
                    : _next,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String get _primaryLabel {
    if (_busy) return '正在保存…';
    if (_step != 4) return '下一步';
    if (_permissionConsent) return '完成并开始使用';
    return '暂不授权，开始使用';
  }

  Widget _stepBody(OndraSkin s, bool compact) {
    switch (_step) {
      case 0:
        return _basicsStep(s, compact);
      case 1:
        return _detailsStep(s);
      case 2:
        return _channelStep(s, compact);
      case 3:
        return _connectionStep(s);
      default:
        return _permissionsStep(s);
    }
  }

  Widget _basicsStep(OndraSkin s, bool compact) {
    final relationOptions = _relationOptions();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel('头像与身份'),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _avatarPicker(s),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _defaults.personaName.isEmpty
                        ? '空谷'
                        : _defaults.personaName,
                    style: ondraText(
                      OndraType.title,
                      weight: OndraWeight.control,
                      color: s.ink,
                      height: 22 / 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _defaults.personaTagline.isEmpty
                        ? '随包人设'
                        : _defaults.personaTagline,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ondraText(
                      OndraType.meta,
                      color: s.ink45,
                      height: 17 / 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: OndraLayout.sectionGap),
        const _SectionLabel('称呼'),
        const SizedBox(height: 10),
        _WizardField(
          label: '她怎么称呼你',
          controller: _address,
          hint: '例如：小满、哥、你',
          helper: '留空时称呼「你」，之后可改。',
          maxLength: 12,
        ),
        const SizedBox(height: 14),
        _WizardField(
          label: '你的界面昵称',
          controller: _nickname,
          hint: '留空表示不指定',
          helper: '只显示在界面里。',
          maxLength: 16,
        ),
        const SizedBox(height: OndraLayout.sectionGap),
        const _SectionLabel('你们的关系'),
        const SizedBox(height: 9),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in relationOptions)
              _RelationChip(
                label: option.value == 'custom'
                    ? '自定义'
                    : option.value == _defaults.relationId
                    ? _defaults.relationLabel
                    : (PersonaRelation.choices[option.key] ??
                          PersonaRelation.legacy[option.key] ??
                          option.value),
                selected: _relationId == option.key,
                onTap: () => setState(() {
                  _relationId = option.key;
                  _error = null;
                }),
              ),
          ],
        ),
        if (_relationId == 'custom') ...[
          const SizedBox(height: 12),
          _WizardField(
            label: '关系名称',
            controller: _relationCustom,
            hint: '例如老师、青梅竹马',
            helper: '只写身份，最多 16 个字。',
            maxLength: 16,
          ),
        ],
      ],
    );
  }

  Widget _avatarPicker(OndraSkin s) {
    return AnimatedBuilder(
      animation: avatarStore,
      builder: (context, _) {
        final pickable = avatarStore.pickerSupported;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            OndraPressable(
              onTap: pickable ? _pickAvatar : null,
              radius: OndraRadius.pill,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  const OndraAvatar(size: 72),
                  if (pickable)
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: s.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: s.line),
                        ),
                        child: Glyph(Glyphs.edit, size: 12, color: s.ink60),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _TextLink(
                  label: pickable ? '更换头像' : '暂不支持更换头像',
                  compact: true,
                  onTap: pickable ? _pickAvatar : null,
                ),
                if (avatarStore.isCustom) ...[
                  Text(' · ', style: ondraText(11, color: s.ink25, height: 1)),
                  _TextLink(label: '恢复默认', compact: true, onTap: _resetAvatar),
                ],
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _detailsStep(OndraSkin s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const _SectionLabel('人格浓度'),
            const Spacer(),
            Text(
              '${t(_toneLabel(_tone))} ${_tone.toString().padLeft(2, '0')}',
              style: ondraText(
                OndraType.meta,
                weight: OndraWeight.control,
                color: s.ink60,
                height: 17 / 12,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _toneDescription(_tone),
          style: ondraText(
            OndraType.meta,
            color: s.ink45,
            height: 17 / 12,
          ),
        ),
        const SizedBox(height: 8),
        _ToneSlider(
          value: _tone,
          onChanged: (value) => setState(() => _tone = value),
        ),
        Row(
          children: [
            Text(
              '克制 0',
              style: ondraText(
                OndraType.caption,
                color: s.ink40,
                height: 14 / 11,
              ),
            ),
            const Spacer(),
            Text(
              '自然 50',
              style: ondraText(
                OndraType.caption,
                color: s.ink40,
                height: 14 / 11,
              ),
            ),
            const Spacer(),
            Text(
              '热情 100',
              style: ondraText(
                OndraType.caption,
                color: s.ink40,
                height: 14 / 11,
              ),
            ),
          ],
        ),
        const SizedBox(height: OndraLayout.sectionGap),
        const _SectionLabel('回复长度'),
        const SizedBox(height: 9),
        _SegmentedControl(
          value: _replyLength,
          options: const [
            _SegmentOption('0', '简短'),
            _SegmentOption('1', '适中'),
            _SegmentOption('2', '详细'),
          ],
          onChanged: (value) => setState(() => _replyLength = value),
        ),
        const SizedBox(height: 20),
        const _SectionLabel('情绪表达'),
        const SizedBox(height: 5),
        Text(
          '选择她表现情绪的门槛。即使不表现，情绪记录仍会保留。',
          style: ondraText(
            OndraType.meta,
            color: s.ink45,
            height: 17 / 12,
          ),
        ),
        const SizedBox(height: 9),
        _SegmentedControl(
          value: _emotion,
          options: const [
            _SegmentOption('subtle', '有起伏就表现'),
            _SegmentOption('open', '明显时才表现'),
          ],
          onChanged: (value) => setState(() => _emotion = value),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            color: s.fillFaint,
            borderRadius: BorderRadius.circular(OndraRadius.xl),
            border: Border.all(color: s.lineFaint),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '分条回复',
                      style: ondraText(
                        13,
                        weight: 500,
                        color: s.ink,
                        height: 18 / 13,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '像聊天一样拆成几条短消息；关闭后整段发送。',
                      style: ondraText(
            OndraType.meta,
            color: s.ink45,
            height: 17 / 12,
          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OndraSwitch(
                value: _splitMessages,
                onChanged: (value) => setState(() => _splitMessages = value),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _channelStep(OndraSkin s, bool compact) {
    final externalAvailable = _defaults.externalChannelsAvailable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!externalAvailable) ...[
          _InlineBanner(
            message: _defaults.externalChannelsUnavailableReason.isEmpty
                ? '当前环境不能保存外部通道凭据，请使用桌面端接入。'
                : _defaults.externalChannelsUnavailableReason,
          ),
          const SizedBox(height: 10),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final twoColumns = constraints.maxWidth >= 360;
            final width = twoColumns
                ? (constraints.maxWidth - 10) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final channel in onboardingChannels)
                  SizedBox(
                    width: width,
                    child: _ChoiceCard(
                      title: channel.name,
                      subtitle: channel.description,
                      mark: channel.mark,
                      badge: channel.external && !externalAvailable
                          ? '需桌面端'
                          : channel.badge,
                      selected: _channelId == channel.id,
                      enabled: !channel.external || externalAvailable,
                      onTap: () => _changeChannel(channel.id),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        Text(
          '外部通道连接到第三方服务；凭据只保存在本机。',
          style: ondraText(
            OndraType.meta,
            color: s.ink45,
            height: 17 / 12,
          ),
        ),
      ],
    );
  }

  Widget _connectionStep(OndraSkin s) {
    final channel = onboardingChannelById(_channelId);
    final spec = channel.pluginId == null
        ? null
        : pluginConfigCatalog[channel.pluginId!];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (channel.external) ...[
          _ConnectedChannelHint(channel: channel),
          const SizedBox(height: 18),
        ],
        const _SectionLabel('模型 API'),
        const SizedBox(height: 5),
        Text(
          '聊天需要的模型来源；自定义 API 需兼容 OpenAI Chat Completions。',
          style: ondraText(
            OndraType.meta,
            color: s.ink45,
            height: 17 / 12,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _ChoiceCard(
                title: '自动来源',
                subtitle: '使用 Magpie 网关',
                mark: '自',
                selected: _modelMode == 'auto',
                onTap: () => setState(() {
                  _modelMode = 'auto';
                  _error = null;
                  _probeMessage = null;
                  _probeOk = null;
                }),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ChoiceCard(
                title: '自定义 API',
                subtitle: '自己的服务与密钥',
                mark: 'A',
                selected: _modelMode == 'custom',
                onTap: () => setState(() {
                  _modelMode = 'custom';
                  _error = null;
                  _probeMessage = null;
                  _probeOk = null;
                }),
              ),
            ),
          ],
        ),
        if (_modelMode == 'auto') ...[
          const SizedBox(height: 12),
          const _SectionNote(
            '自动来源使用本机 Magpie 网关（127.0.0.1:3425），需要本机已安装并运行 '
            'Magpie；没有运行时请选择「自定义 API」。',
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OndraSmallButton(
              label: _probing ? '检查中…' : '检查本机网关',
              height: 29,
              fontSize: 12,
              filled: false,
              onTap: _probing ? null : _probeConnection,
            ),
          ),
        ],
        if (_modelMode == 'custom') ...[
          const SizedBox(height: 14),
          _WizardField(
            label: 'API 基础地址',
            controller: _baseUrl,
            hint: 'https://api.openai.com/v1',
            helper: '填写服务商提供的 OpenAI 兼容接口地址。',
            keyboardType: TextInputType.url,
            onChanged: (_) {
              setState(() {});
              _resetProbe();
            },
          ),
          const SizedBox(height: 12),
          _WizardField(
            label: '模型 ID',
            controller: _modelId,
            hint: '服务商提供的模型名称',
            onChanged: (_) => _resetProbe(),
          ),
          const SizedBox(height: 12),
          _WizardField(
            label: 'API Key',
            controller: _apiKey,
            hint:
                _defaults.apiKeyConfigured &&
                    _baseUrl.text.trim() == _defaults.apiBaseUrl
                ? '已保存，地址不变时留空沿用'
                : '服务商提供的密钥',
            helper: '密钥只写入本机凭据文件，不进入普通配置文件。',
            secret: true,
            onChanged: (_) => _resetProbe(),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OndraSmallButton(
              label: _probing ? '测试中…' : '测试连接',
              height: 29,
              fontSize: 12,
              filled: false,
              onTap: _probing ? null : _probeConnection,
            ),
          ),
          const SizedBox(height: 5),
          const _SectionNote('只请求你填写的地址，不会发到其他服务。'),
        ],
        if (_probeMessage != null) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: _InlineBanner(
              message: _probeMessage!,
              error: _probeOk == false,
            ),
          ),
        ],
        if (spec != null) ...[
          const SizedBox(height: OndraLayout.sectionGap),
          _SectionLabel(t('{name} 凭据', {'name': t(channel.name)})),
          const SizedBox(height: 5),
          Text(
            '填写后保存到本机并启用；也可以稍后在「插件扩展」里配置。',
            style: ondraText(
              OndraType.meta,
              color: s.ink45,
              height: 17 / 12,
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < spec.fields.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _channelField(s, channel.pluginId!, spec.fields[i]),
          ],
        ],
      ],
    );
  }

  Widget _channelField(OndraSkin s, String pluginId, PluginField field) {
    final key = _channelControllerKey(pluginId, field.key);
    if (field.kind == PluginValueKind.secret) {
      final configured = _defaults.channelSecretsConfigured.contains(key);
      return _WizardField(
        label: field.label,
        controller: _channelControllers.putIfAbsent(
          key,
          () => TextEditingController(),
        ),
        hint: configured
            ? '已保存，留空沿用'
            : t('填写{label}', {'label': t(field.label)}),
        secret: true,
      );
    }
    final controller = _channelControllers.putIfAbsent(
      key,
      () => TextEditingController(text: '${field.initial}'),
    );
    String? helper;
    TextInputType? keyboard;
    if (field.kind == PluginValueKind.integer) {
      helper = t('范围 {min}–{max}', {'min': field.min, 'max': field.max});
      keyboard = TextInputType.number;
    } else if (field.kind == PluginValueKind.url) {
      helper = 'HTTP 或 HTTPS 地址';
      keyboard = TextInputType.url;
    }
    return _WizardField(
      label: field.label,
      controller: controller,
      hint: '${field.initial}',
      helper: helper,
      keyboardType: keyboard,
    );
  }

  Widget _permissionsStep(OndraSkin s) {
    final requiredReady = _requiredPermissionsReady;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const _SectionLabel('本机权限'),
            const Spacer(),
            _TextLink(
              label: _permissionsLoading ? '检查中…' : '重新检查',
              onTap: _permissionsLoading ? null : _loadPermissions,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_permissionError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _InlineBanner(message: _permissionError!, error: true),
          ),
        if (_permissions.isEmpty && _permissionsLoading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: s.ink45,
                ),
              ),
            ),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: s.fillFaint,
              borderRadius: BorderRadius.circular(OndraRadius.xl),
            ),
            child: Column(
              children: [
                for (var i = 0; i < _permissions.length; i++)
                  _PermissionRow(
                    permission: _permissions[i],
                    last: i == _permissions.length - 1,
                    busy: _permissionBusy == _permissions[i].id,
                    onAction: _permissions[i].actionLabel == null
                        ? null
                        : () => _handlePermission(
                            _permissions[i].id,
                            _permissions[i].actionLabel,
                          ),
                  ),
              ],
            ),
          ),
        if (!_permissionsLoading && !requiredReady)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: _InlineBanner(
              message: '文件读写与启动本机内核是运行必需项，请先处理后再开始使用。',
              error: true,
            ),
          ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            color: s.fillFaint,
            borderRadius: BorderRadius.circular(OndraRadius.xl),
            border: Border.all(color: s.lineFaint),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '允许空谷在需要时申请系统权限',
                      style: ondraText(
                        13,
                        weight: 500,
                        color: s.ink,
                        height: 18 / 13,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '通知与屏幕录制只会在用到对应功能时申请；之后也可以在设置里恢复。',
                      style: ondraText(
            OndraType.meta,
            color: s.ink45,
            height: 17 / 12,
          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OndraSwitch(
                value: _permissionConsent,
                onChanged: (value) => setState(() {
                  _permissionConsent = value;
                  _error = null;
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '文件读写与启动内核是运行必需项；通知与屏幕录制可选。',
          style: ondraText(
            OndraType.meta,
            color: s.ink45,
            height: 17 / 12,
          ),
        ),
      ],
    );
  }
}

class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.step, required this.total});

  final int step;
  final int total;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(1),
      child: SizedBox(
        height: 2,
        child: Stack(
          children: [
            Container(color: s.lineFaint),
            FractionallySizedBox(
              widthFactor: (step + 1) / total,
              child: Container(color: s.ink60),
            ),
          ],
        ),
      ),
    );
  }
}

class _RailStep extends StatelessWidget {
  const _RailStep({
    required this.index,
    required this.label,
    required this.active,
    required this.done,
  });

  final int index;
  final String label;
  final bool active;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final fg = active
        ? s.ink
        : done
        ? s.ink60
        : s.ink30;
    return Row(
      children: [
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? s.inverse
                : done
                ? s.fillSelected
                : s.fill,
            shape: BoxShape.circle,
            border: Border.all(color: active ? s.inverse : s.lineCard),
          ),
          child: done && !active
              ? Glyph(Glyphs.check, size: 11, color: s.ink60)
              : Text(
                  '${index + 1}',
                  style: ondraText(
                    11,
                    weight: 600,
                    color: active
                        ? (s.dark ? const Color(0xFF101318) : Colors.white)
                        : s.ink45,
                    height: 1,
                  ),
                ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ondraText(
              OndraType.body,
              weight: active ? OndraWeight.control : OndraWeight.body,
              color: fg,
              height: 19 / 13,
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Text(
      label,
      style: ondraText(
        OndraType.meta,
        weight: OndraWeight.control,
        color: s.ink60,
        height: 17 / 12,
      ),
    );
  }
}

class _TextLink extends StatelessWidget {
  const _TextLink({
    required this.label,
    required this.onTap,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return OndraLinkButton(
      label: label,
      onTap: onTap,
      fontSize: compact ? 11 : 12,
      color: s.ink60,
      padding: EdgeInsets.symmetric(vertical: compact ? 4 : 3),
    );
  }
}

class _SectionNote extends StatelessWidget {
  const _SectionNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Text(
      text,
      style: ondraText(OndraType.meta, color: s.ink60, height: 18 / 12),
    );
  }
}

class _InlineBanner extends StatelessWidget {
  const _InlineBanner({required this.message, this.error = false});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final color = error ? OndraColor.danger : s.ink60;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: error ? OndraColor.danger.withValues(alpha: 0.08) : s.fill,
        borderRadius: BorderRadius.circular(OndraRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Glyph(Glyphs.info, size: 13, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: ondraText(OndraType.meta, color: color, height: 18 / 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _WizardField extends StatelessWidget {
  const _WizardField({
    required this.label,
    required this.controller,
    this.hint,
    this.helper,
    this.secret = false,
    this.maxLength,
    this.keyboardType,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? helper;
  final bool secret;
  final int? maxLength;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: ondraText(
            OndraType.body,
            weight: OndraWeight.control,
            color: s.ink,
            height: 18 / 13,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: s.field,
            borderRadius: BorderRadius.circular(OndraRadius.lg),
            border: Border.all(color: s.line),
          ),
          child: TextField(
            controller: controller,
            obscureText: secret,
            enableSuggestions: !secret,
            autocorrect: false,
            maxLength: maxLength,
            keyboardType: keyboardType,
            onChanged: onChanged,
            textInputAction: TextInputAction.done,
            cursorColor: OndraColor.accent,
            style: ondraText(OndraType.control, color: s.ink, height: 20 / 14),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              hintText: hint,
              hintStyle: ondraText(
                OndraType.control,
                color: s.ink40,
                height: 20 / 14,
              ),
              counterText: '',
            ),
          ),
        ),
        if (helper != null && helper!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            helper!,
            style: ondraText(
              OndraType.meta,
              color: s.ink45,
              height: 17 / 12,
            ),
          ),
        ],
      ],
    );
  }
}

class _SegmentedControl extends StatelessWidget {
  const _SegmentedControl({
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String value;
  final List<_SegmentOption> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: s.fill,
        borderRadius: BorderRadius.circular(OndraRadius.xl),
      ),
      child: Row(
        children: [
          for (final option in options)
            Expanded(
              child: OndraPressable(
                onTap: () => onChanged(option.value),
                radius: 9,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: value == option.value
                        ? (s.dark ? s.fillSelected : s.surface)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: value == option.value
                          ? s.lineCard
                          : Colors.transparent,
                    ),
                  ),
                  child: Text(
                    option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ondraText(
                      OndraType.body,
                      weight: value == option.value
                          ? OndraWeight.control
                          : OndraWeight.body,
                      color: value == option.value ? s.ink : s.ink60,
                      height: 20 / 13,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SegmentOption {
  const _SegmentOption(this.value, this.label);

  final String value;
  final String label;
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.title,
    required this.subtitle,
    required this.mark,
    required this.selected,
    required this.onTap,
    this.badge,
    this.enabled = true,
  });

  final String title;
  final String subtitle;
  final String mark;
  final String? badge;
  final bool selected;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final card = OndraPressable(
      onTap: enabled ? onTap : null,
      radius: OndraRadius.xl,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        constraints: const BoxConstraints(minHeight: 76),
        padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
        decoration: BoxDecoration(
          color: selected ? s.fillSelected : s.fillFaint,
          borderRadius: BorderRadius.circular(OndraRadius.xl),
          border: selected
              ? Border.all(color: s.ink.withValues(alpha: 0.45))
              : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? s.inverse : s.surface,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                mark,
                style: ondraText(
                  OndraType.body,
                  weight: OndraWeight.strong,
                  color: selected
                      ? (s.dark ? const Color(0xFF101318) : Colors.white)
                      : s.ink60,
                  height: 1,
                ),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ondraText(
                            OndraType.control,
                            weight: OndraWeight.control,
                            color: s.ink,
                            height: 20 / 14,
                          ),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: s.surface,
                            borderRadius: BorderRadius.circular(
                              OndraRadius.pill,
                            ),
                            border: Border.all(color: s.line),
                          ),
                          child: Text(
                            badge!,
                            style: ondraText(
                              OndraType.caption,
                              weight: OndraWeight.control,
                              color: s.ink60,
                              height: 14 / 11,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ondraText(
                      OndraType.meta,
                      color: s.ink45,
                      height: 17 / 12,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              Padding(
                padding: const EdgeInsets.only(left: 4, top: 3),
                child: Glyph(Glyphs.check, size: 13, color: s.ink),
              ),
          ],
        ),
      ),
    );
    return Opacity(opacity: enabled ? 1 : 0.45, child: card);
  }
}

class _ConnectedChannelHint extends StatelessWidget {
  const _ConnectedChannelHint({required this.channel});

  final OnboardingChannel channel;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: s.fillFaint,
        borderRadius: BorderRadius.circular(OndraRadius.xl),
      ),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: s.inverse,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              channel.mark,
              style: ondraText(
                12,
                weight: 600,
                color: s.dark ? const Color(0xFF101318) : Colors.white,
                height: 1,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              t('正在设置：{name}', {'name': t(channel.name)}),
              style: ondraText(
                OndraType.body,
                weight: OndraWeight.control,
                color: s.ink,
                height: 19 / 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RelationChip extends StatelessWidget {
  const _RelationChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return OndraPressable(
      onTap: onTap,
      radius: OndraRadius.pill,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? s.inverse : s.fillFaint,
          borderRadius: BorderRadius.circular(OndraRadius.pill),
          border: Border.all(color: selected ? s.inverse : s.line),
        ),
        child: Text(
          label,
          style: ondraText(
            OndraType.body,
            weight: selected ? OndraWeight.control : OndraWeight.body,
            color: selected
                ? (s.dark ? const Color(0xFF101318) : Colors.white)
                : s.ink60,
            height: 18 / 13,
          ),
        ),
      ),
    );
  }
}

class _ToneSlider extends StatelessWidget {
  const _ToneSlider({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  void _update(double dx, double width) {
    final trackWidth = math.max(0.0, width - 16);
    if (trackWidth == 0) return;
    final ratio = ((dx - 8) / trackWidth).clamp(0.0, 1.0);
    final next = ((ratio * 20).round() * 5).clamp(0, 100);
    if (next != value) onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return Semantics(
      slider: true,
      label: '人格浓度',
      value: '$value',
      increasedValue: '${math.min(100, value + 5)}',
      decreasedValue: '${math.max(0, value - 5)}',
      onIncrease: value < 100
          ? () => onChanged(math.min(100, value + 5))
          : null,
      onDecrease: value > 0 ? () => onChanged(math.max(0, value - 5)) : null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final trackWidth = math.max(0.0, width - 16);
          final ratio = value / 100;
          final thumbLeft = 8 + ratio * trackWidth - 8;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => _update(details.localPosition.dx, width),
            onHorizontalDragStart: (details) =>
                _update(details.localPosition.dx, width),
            onHorizontalDragUpdate: (details) =>
                _update(details.localPosition.dx, width),
            child: SizedBox(
              height: 32,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 8,
                    right: 8,
                    top: 14,
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: s.line,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 8,
                    top: 14,
                    width: ratio * trackWidth,
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: s.ink,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Positioned(
                    left: thumbLeft,
                    top: 8,
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: s.surface,
                        shape: BoxShape.circle,
                        border: Border.all(color: s.ink, width: 1.4),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.permission,
    required this.last,
    required this.busy,
    this.onAction,
  });

  final OnboardingPermissionInfo permission;
  final bool last;
  final bool busy;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final label = switch (permission.granted) {
      true => '已授权',
      false => '未授权',
      null => '待确认',
    };
    // 已授权是常态，用中性色圆点；只有未授权（异常）才用语义红。
    // 绿色圆点只保留给真实在线/连接状态。
    final color = switch (permission.granted) {
      true => s.ink60,
      false => OndraColor.danger,
      null => s.ink45,
    };
    final dotColor = switch (permission.granted) {
      true => s.ink25,
      false => OndraColor.danger,
      null => s.ink45,
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: s.lineFaint, width: 1)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  permission.name,
                  style: ondraText(
                    OndraType.body,
                    weight: OndraWeight.control,
                    color: s.ink,
                    height: 19 / 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  permission.detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: ondraText(
                    OndraType.meta,
                    color: s.ink45,
                    height: 17 / 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text(
                  label,
                  style: ondraText(
                    OndraType.meta,
                    weight: OndraWeight.control,
                    color: color,
                    height: 17 / 12,
                  ),
                ),
              ),
              if (onAction != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: _TextLink(
                    label: busy ? '处理中…' : permission.actionLabel!,
                    compact: true,
                    onTap: busy ? null : onAction,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WizardButton extends StatelessWidget {
  const _WizardButton({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final enabled = onTap != null;
    final bg = primary
        ? (enabled ? s.inverse : (s.dark ? s.fillSelected : s.fill))
        : Colors.transparent;
    final fg = primary
        ? (enabled
              ? (s.dark ? const Color(0xFF101318) : Colors.white)
              : s.ink30)
        : (enabled ? s.ink60 : s.ink25);
    return OndraPressable(
      onTap: onTap,
      radius: OndraRadius.lg,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        height: 40,
        padding: EdgeInsets.symmetric(horizontal: primary ? 20 : 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(OndraRadius.lg),
          border: primary ? null : Border.all(color: s.line),
        ),
        child: Text(
          label,
          style: ondraText(
            OndraType.control,
            weight: OndraWeight.control,
            color: fg,
            height: 20 / 14,
          ),
        ),
      ),
    );
  }
}
