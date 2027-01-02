import 'dart:math';

import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../../app/desktop_picker.dart';
import '../../../../../../app/keychain.dart';
import '../../../../../app/i18n.dart' show t;
import '../../../../../design/dialog.dart';
import '../../../../../design/primitives.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../ondra-settings/ui/profile_config.dart';
import '../../contracts/plugin_config_catalog.dart';
import 'plugin_config_files.dart';
import 'plugin_options.dart';

class PluginConfigDialog extends StatefulWidget {
  const PluginConfigDialog({
    super.key,
    required this.id,
    required this.spec,
    this.title,
  });

  final String id;
  final PluginConfigSpec spec;
  final String? title;

  @override
  State<PluginConfigDialog> createState() => _PluginConfigDialogState();
}

class _PluginConfigDialogState extends State<PluginConfigDialog> {
  late final Map<String, String> _initial;
  final _controllers = <String, TextEditingController>{};
  final _remove = <String>{};
  final _values = <String, String>{};
  String? _error;
  bool _saving = false;
  bool _advanced = false;

  bool get _rhythm => widget.id == 'ondra-rhythm';
  bool get _split => _values['max-messages'] != '1';

  String _initialOption(PluginField field) {
    if (_rhythm && field.key == replyMessageLimitField.key) {
      return '$replyMessageLimit';
    }
    final value = readPluginOption(widget.id, field);
    if (!_rhythm || field.kind != PluginValueKind.choice) return value;
    if (field.key == 'chars-per-second') {
      // Map older exact values to a label, but leave the original profile
      // untouched until this particular preference is changed.
      final speed = double.tryParse(value) ?? 6;
      return speed >= 9 ? '12' : (speed < 4.5 ? '3' : '6');
    }
    return field.options.containsKey(value) ? value : '${field.initial}';
  }

  bool _applies(PluginField field) {
    if (!_rhythm) return true;
    return switch (field.key) {
      'reply-wait' || 'max-messages' => true,
      'night-start' ||
      'night-end' => _split && _values['night-enabled'] == 'true',
      _ => _split,
    };
  }

  @override
  void initState() {
    super.initState();
    _initial = {
      for (final field in widget.spec.fields) field.key: _initialOption(field),
    };
    for (final field in widget.spec.fields) {
      _values[field.key] = _initial[field.key]!;
      _controllers[field.key] = TextEditingController(
        text: field.kind == PluginValueKind.secret ? '' : _initial[field.key],
      );
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(PluginField field) async {
    final selected = field.kind == PluginValueKind.directory
        ? await DesktopPicker.pickDirectory(field.label)
        : await DesktopPicker.pickFile(prompt: field.label);
    if (selected != null && mounted) _controllers[field.key]!.text = selected;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final edits = <String, Object?>{};
    final credentials = <String, String>{};
    final written = <String>[];
    try {
      for (final field in widget.spec.fields) {
        if (field.kind == PluginValueKind.secret || !_applies(field)) continue;
        final value = switch (field.kind) {
          PluginValueKind.toggle ||
          PluginValueKind.choice => _values[field.key]!,
          _ => _controllers[field.key]!.text,
        };
        if (value == _initial[field.key]) continue;
        try {
          final parsed = field.parse(value);
          if (parsed is String && parsed.isNotEmpty) {
            if (field.kind == PluginValueKind.file ||
                field.kind == PluginValueKind.directory) {
              if (field.extension != null &&
                  !parsed.toLowerCase().endsWith(field.extension!)) {
                throw FormatException('请选择 ${field.extension} 文件');
              }
              validatePluginPath(
                parsed,
                directory: field.kind == PluginValueKind.directory,
              );
            }
          }
          edits[field.key] = parsed;
        } on FormatException catch (error) {
          throw FormatException('${field.label}：${error.message}');
        }
      }
      final endpoint = widget.spec.endpointKey;
      final endpointChanged =
          (endpoint != null && edits.containsKey(endpoint)) ||
          (edits.containsKey('provider') &&
              widget.spec.fields.any((f) => f.kind == PluginValueKind.secret));
      for (final field in widget.spec.fields.where(
        (f) => f.kind == PluginValueKind.secret,
      )) {
        final legacy = _legacyKey(field.key);
        if (_remove.contains(field.key)) {
          edits[field.key] = legacy == null ? '' : null;
          if (legacy != null) edits[legacy] = null;
          continue;
        }
        final secret = field.parse(_controllers[field.key]!.text) as String;
        if (secret.isEmpty) {
          if (endpointChanged && _hasCredential(field.key)) {
            throw FormatException('服务地址已更改，请重新填写或移除${field.label}');
          }
          continue;
        }
        final random = Random.secure();
        final suffix = List.generate(
          18,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join().toUpperCase();
        final ref = 'ONDRA_PLUGIN_$suffix';
        credentials[ref] = secret;
        edits[field.key] = ref;
        if (legacy != null) edits[legacy] = null;
      }
      if (edits.containsKey('worldbook-file')) {
        final path = edits['worldbook-file'] as String;
        edits['worldbook-file'] = path.isEmpty
            ? 'worldbook.json'
            : await importPluginWorldbook(path);
        if (path.isNotEmpty) edits['load-file'] = true;
      }
      for (final credential in credentials.entries) {
        final result = await Keychain.write(credential.key, credential.value);
        if (!result.ok) throw FormatException(result.message);
        written.add(credential.key);
      }
      final result = savePluginOptions(widget.id, edits, allowInactive: true);
      if (!result.ok) throw FormatException(result.error ?? '配置未保存');
      if (mounted) OndraDialog.close(context, result.changed);
    } catch (error) {
      for (final key in written) {
        await Keychain.erase(key);
      }
      if (mounted) {
        setState(() {
          if (_rhythm && _split) _advanced = true;
          _error = error is FormatException
              ? error.message
              : '无法保存配置，请检查文件格式和数据目录权限。';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static String? _legacyKey(String key) =>
      key.endsWith('Ref') ? key.substring(0, key.length - 3) : null;

  bool _hasCredential(String key) {
    final legacy = _legacyKey(key);
    return _initial[key]!.isNotEmpty ||
        (legacy != null &&
            (readPluginConfigField(widget.id, legacy)?.isNotEmpty ?? false));
  }

  @override
  Widget build(BuildContext context) {
    final skin = OndraSkin.of(context);
    final help = widget.spec.help;
    return OndraDialog(
      title: widget.title ?? widget.spec.title,
      width: 448,
      body: [if (help != null) t(help), t('保存后重启空谷，内核会读取新配置。')].join('\n'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final field in widget.spec.fields)
            if (!_rhythm ||
                (field.kind == PluginValueKind.choice && _applies(field)))
              _row(field),
          if (_rhythm && _split) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _advanced = !_advanced),
                icon: Icon(_advanced ? Icons.expand_less : Icons.expand_more),
                label: const Text('高级设置'),
                style: TextButton.styleFrom(foregroundColor: skin.ink),
              ),
            ),
            if (_advanced) ...[
              const SizedBox(height: 8),
              for (final field in widget.spec.fields)
                if (field.kind != PluginValueKind.choice && _applies(field))
                  _row(field),
            ],
          ],
          if (_error != null)
            Text(
              _error!,
              style: ondraText(
                OndraType.meta,
                color: OndraColor.danger,
                height: 18 / 12,
              ),
            ),
        ],
      ),
      actions: [
        const OndraDialogButton(label: '取消'),
        OndraDialogButton(
          label: _saving ? '保存中…' : '保存设置',
          filled: true,
          closeAfter: false,
          onTap: _save,
        ),
      ],
    );
  }

  Widget _row(PluginField field) {
    // 根据弹窗实际可用宽度收紧两排长选项，保留触控高度。放大字号时仍可换行。
    final adaptive =
        _rhythm && (field.key == 'reply-wait' || field.key == 'max-messages');
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: adaptive
          ? LayoutBuilder(
              builder: (_, constraints) =>
                  _field(field, compact: constraints.maxWidth < 308),
            )
          : _field(field),
    );
  }

  Widget _field(PluginField field, {bool compact = false}) {
    final skin = OndraSkin.of(context);
    final value = _values[field.key]!;
    if (field.kind == PluginValueKind.toggle) {
      return Row(
        children: [
          Expanded(
            child: Text(
              field.label,
              style: ondraText(
                OndraType.body,
                weight: OndraWeight.control,
                color: skin.ink,
                height: 20 / 13,
              ),
            ),
          ),
          OndraSwitch(
            value: value == 'true',
            onChanged: _saving
                ? null
                : (on) => setState(() => _values[field.key] = '$on'),
          ),
        ],
      );
    }
    if (field.kind == PluginValueKind.choice) {
      // 桌面弹窗在根 Overlay 中，Navigator 的下拉菜单可能被它遮挡。
      // 选项直接在当前弹窗里按可用宽度换行，选中后仍由「保存设置」统一提交。
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            field.label,
            style: ondraText(
              OndraType.body,
              weight: OndraWeight.control,
              color: skin.ink,
              height: 20 / 13,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: compact ? 6 : 8,
            runSpacing: 4,
            children: [
              for (final option in field.options.entries)
                ChoiceChip(
                  padding: compact
                      ? const EdgeInsets.symmetric(horizontal: 4, vertical: 8)
                      : null,
                  labelPadding: compact
                      ? const EdgeInsets.symmetric(horizontal: 3)
                      : null,
                  label: Text(
                    option.value,
                    style: ondraText(
                      OndraType.body,
                      weight: value == option.key
                          ? OndraWeight.control
                          : OndraWeight.body,
                      color: value == option.key ? skin.ink : skin.ink60,
                      height: 20 / 13,
                    ),
                  ),
                  selected: value == option.key,
                  showCheckmark: true,
                  checkmarkColor: skin.ink,
                  selectedColor: skin.fillSelected,
                  backgroundColor: skin.fillFaint,
                  labelStyle: ondraText(
                    OndraType.body,
                    color: value == option.key ? skin.ink : skin.ink60,
                    height: 20 / 13,
                  ),
                  side: BorderSide(
                    color: value == option.key
                        ? skin.ink60
                        : skin.lineFaint,
                  ),
                  onSelected: _saving
                      ? null
                      : (selected) {
                          if (selected) {
                            setState(() => _values[field.key] = option.key);
                          }
                        },
                ),
            ],
          ),
        ],
      );
    }
    final secret = field.kind == PluginValueKind.secret;
    final picker = const {
      PluginValueKind.file,
      PluginValueKind.directory,
      PluginValueKind.worldbook,
    }.contains(field.kind);
    return TextField(
      controller: _controllers[field.key],
      enabled: !_saving && !_remove.contains(field.key),
      obscureText: secret,
      autocorrect: !secret,
      enableSuggestions: !secret,
      keyboardType: field.kind == PluginValueKind.integer
          ? TextInputType.number
          : TextInputType.text,
      style: ondraText(OndraType.body, color: skin.ink),
      decoration: InputDecoration(
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(OndraRadius.md),
          borderSide: BorderSide(color: skin.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(OndraRadius.md),
          borderSide: BorderSide(color: skin.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(OndraRadius.md),
          borderSide: const BorderSide(color: OndraColor.accent, width: 1.4),
        ),
        labelStyle: ondraText(OndraType.meta, color: skin.ink60),
        floatingLabelStyle: ondraText(OndraType.meta, color: skin.ink60),
        labelText: t(field.label),
        hintText: secret
            ? '留空沿用现有凭据'
            : field.kind == PluginValueKind.time
            ? 'HH:mm'
            : null,
        suffixIcon: picker
            ? TextButton(
                onPressed: _saving ? null : () => _pick(field),
                child: Text(
                  field.kind == PluginValueKind.directory ? '选择文件夹' : '选择文件',
                ),
              )
            : secret && _hasCredential(field.key)
            ? TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                        if (!_remove.add(field.key)) {
                          _remove.remove(field.key);
                        }
                      }),
                child: Text(_remove.contains(field.key) ? '撤销移除' : '移除'),
              )
            : null,
      ),
    );
  }
}
