import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../design/dialog.dart';
import '../../../../../design/format.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../ondra-settings/ui/settings_client.dart';
import '../../contracts/memory_current.dart';
import 'memory_source.dart';
import 'memory_types.dart';

Future<List<MemoryVersion>> Function(String) memoryHistoryLoader =
    loadMemoryHistory;

class MemoryHistoryDialog extends StatefulWidget {
  const MemoryHistoryDialog({
    super.key,
    required this.record,
    required this.persona,
  });

  final MemoryRecord record;
  final String? persona;

  @override
  State<MemoryHistoryDialog> createState() => _MemoryHistoryDialogState();
}

class _MemoryHistoryDialogState extends State<MemoryHistoryDialog> {
  late final _history = memoryHistoryLoader(widget.record.id);
  String? _sessionId;

  @override
  void initState() {
    super.initState();
    _sessionId = currentMemorySessionId;
    memoryScopeChanges.addListener(_checkScope);
  }

  void _checkScope() {
    if (widget.persona == currentMemoryPersona &&
        _sessionId == currentMemorySessionId) {
      return;
    }
    memoryScopeChanges.removeListener(_checkScope);
    OndraDialog.close(context);
  }

  @override
  void dispose() {
    memoryScopeChanges.removeListener(_checkScope);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    return OndraDialog(
      title: '来源与变更',
      width: 470,
      content: FutureBuilder<List<MemoryVersion>>(
        future: _history,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Text(
              '正在读取…',
              style: ondraText(OndraType.meta, color: s.ink60, height: 19 / 12),
            );
          }
          if (snapshot.hasError) {
            return Text(
              '暂时读不到变更记录。',
              style: ondraText(OndraType.meta, color: s.ink60, height: 19 / 12),
            );
          }
          final versions = snapshot.data ?? const [];
          if (versions.isEmpty ||
              widget.persona != currentMemoryPersona ||
              _sessionId != currentMemorySessionId) {
            return Text(
              '这条记忆已不可见。',
              style: ondraText(OndraType.meta, color: s.ink60, height: 19 / 12),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (settingsClient.developerMode) ...[
                SelectableText(
                  '记忆 ID  ${widget.record.id}\n'
                  '类别  ${widget.record.category}   显著度  ${widget.record.salience.toStringAsFixed(1)}',
                  style: ondraText(
                    OndraType.meta,
                    color: s.ink60,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              for (final version in versions) ...[
                if (version != versions.first)
                  Divider(height: 30, thickness: 1, color: s.lineFaint),
                _VersionDetail(
                  version: version,
                  latest: version == versions.first,
                ),
              ],
            ],
          );
        },
      ),
      actions: const [OndraDialogButton(label: '关闭')],
    );
  }
}

class _VersionDetail extends StatelessWidget {
  const _VersionDetail({required this.version, required this.latest});

  final MemoryVersion version;
  final bool latest;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final meta = ondraText(OndraType.meta, color: s.ink60, height: 1.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          children: [
            Text(
              version.version == 1
                  ? '首次记录'
                  : latest
                  ? '最近修改'
                  : '曾经修改',
              style: ondraText(
                OndraType.meta,
                weight: OndraWeight.control,
                color: s.ink80,
                height: 1.5,
              ),
            ),
            if (version.at != null) Text(_stamp(version.at!), style: meta),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          version.text,
          style: ondraText(
            latest ? OndraType.control : OndraType.body,
            color: latest ? s.ink : s.ink80,
            height: 1.55,
          ),
        ),
        if (version.sources.isEmpty) ...[
          const SizedBox(height: 6),
          Text('没有可核对的原话', style: meta),
        ],
        for (final source in version.sources)
          Container(
            margin: const EdgeInsets.only(top: OndraSpace.x3),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: BoxDecoration(
              color: s.fillFaint,
              borderRadius: BorderRadius.circular(OndraRadius.md),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    Text(switch (source.role) {
                      'user' => '你',
                      'assistant' => '角色',
                      'action' => '行动',
                      _ => '工具',
                    }, style: meta),
                    if (source.at != null)
                      Text(_stamp(source.at!), style: meta),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '“${source.quote}”',
                  style: ondraText(
                    OndraType.body,
                    color: s.ink80,
                    height: 1.55,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

String _stamp(DateTime at) => ondraTimestamp(at);
