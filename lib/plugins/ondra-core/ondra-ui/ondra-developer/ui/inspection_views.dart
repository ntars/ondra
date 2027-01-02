import 'dart:async';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../app/kernel_status.dart';
import '../../../../../app/version.dart';
import '../../../../../design/format.dart';
import '../../../../../design/form_factor.dart';
import '../../../../../design/glyph.dart';
import '../../../../../design/motion.dart';
import '../../../../../design/page_frame.dart';
import '../../../../../design/primitives.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../ondra-chat/ui/chat_client.dart';
import '../../ondra-plugins/ui/plugins_client.dart';
import '../../ondra-settings/ondra-persona/ui/persona_client.dart';
import '../../ondra-settings/ui/settings_client.dart';
import '../../contracts/settings_spec.dart';
import '../../ondra-settings/ui/settings_targets.dart';
import '../../ondra-status/ui/status_types.dart';
import 'inspection.dart';

part 'inspection_widgets.dart';
part 'inspection_sections.dart';
part 'turn_details.dart';
part 'advanced_log.dart';

/// Keep diagnostic state local to its host. A role change or wipe drops
/// open disclosures, search text and pending reads with their previous owner.
class _ForCurrentChat extends StatelessWidget {
  const _ForCurrentChat(this.builder);
  final Widget Function(ChatClient) builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settingsClient,
    builder: (context, _) {
      if (!settingsClient.developerMode) return const SizedBox.shrink();
      return ValueListenableBuilder<Object>(
        valueListenable: foregroundHistory,
        builder: (context, owner, _) {
          final client = chatClient;
          return ListenableBuilder(
            key: ObjectKey(owner),
            listenable: client.inspection,
            builder: (context, _) => builder(client),
          );
        },
      );
    },
  );
}

/// Read the existing status projection only when its host needs it. This
/// widget never opens a transport or asks an inactive character to connect.
class _LiveReadings extends StatefulWidget {
  const _LiveReadings({required this.client, required this.builder});
  final ChatClient client;
  final List<Widget> Function(Map<String, dynamic> readings) builder;

  @override
  State<_LiveReadings> createState() => _LiveReadingsState();
}

class _LiveReadingsState extends State<_LiveReadings> {
  late bool _connected;
  late bool _busy;
  int _generation = 0;
  bool _loading = false;
  Map<String, dynamic>? _data;
  DateTime? _sampled;

  @override
  void initState() {
    super.initState();
    _connected = widget.client.connected;
    _busy = widget.client.busy;
    widget.client.addListener(_changed);
    _read();
  }

  void _changed() {
    final client = widget.client;
    final refresh = _connected != client.connected || (_busy && !client.busy);
    _connected = client.connected;
    _busy = client.busy;
    if (refresh) _read();
  }

  Future<void> _read() async {
    final id = ++_generation;
    final client = widget.client;
    if (!mounted ||
        !client.inspection.enabled ||
        !identical(client, chatClient)) {
      return;
    }
    if (!_connected) {
      setState(() {
        _loading = false;
        _data = null;
        _sampled = null;
      });
      return;
    }
    setState(() => _loading = true);
    Map<String, dynamic>? readings;
    try {
      final status = await client.readInspectionStatus();
      if (status?['inspection'] case final Map<String, dynamic> values) {
        readings = {...values, 'version': status?['version']};
      }
    } catch (_) {
      // An optional read must not surface as a chat or settings error.
    }
    if (!mounted ||
        id != _generation ||
        !identical(client, chatClient) ||
        !client.inspection.enabled) {
      return;
    }
    setState(() {
      _data = readings;
      _sampled = readings == null ? null : DateTime.now();
      _loading = false;
    });
  }

  @override
  void dispose() {
    widget.client.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: _Hint(
              !_connected
                  ? '内核未连接'
                  : _loading
                  ? '正在读取…'
                  : _sampled == null
                  ? '暂时没有运行读数'
                  : '采样于 ${_time(_sampled!)}',
            ),
          ),
          IconButton(
            tooltip: '刷新读数',
            icon: const Icon(Icons.refresh_rounded, size: 18),
            onPressed: _loading || !_connected ? null : _read,
          ),
        ],
      ),
      if (_data case final readings?) ...widget.builder(readings),
    ],
  );
}
