import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../design/dialog.dart';
import '../../../../../design/format.dart';
import '../../../../../design/primitives.dart';
import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../contracts/memory_current.dart';

typedef ArchiveRequest = Future<Map<String, dynamic>?> Function(
  Map<String, dynamic>,
);
ArchiveRequest? memoryArchiveRequest;

typedef _ArchiveItem = ({
  String id,
  String label,
  String text,
  DateTime date,
  String? version,
  String? locked,
});

_ArchiveItem _parseItem(dynamic row) => (
  id: row['id'] as String,
  label: row['label'] as String,
  text: row['text'] as String,
  date: DateTime.fromMillisecondsSinceEpoch(row['createdAt'] as int),
  version: row['version'] as String?,
  locked: row['locked'] as String?,
);

class MemoryArchiveDialog extends StatefulWidget {
  const MemoryArchiveDialog({
    super.key,
    required this.persona,
    required this.onRestored,
  });

  final String? persona;
  final VoidCallback onRestored;

  @override
  State<MemoryArchiveDialog> createState() => _MemoryArchiveDialogState();
}

class _MemoryArchiveDialogState extends State<MemoryArchiveDialog> {
  final _pages = <int>[0];
  List<_ArchiveItem> _items = const [];
  int? _next;
  _ArchiveItem? _confirming;
  bool _busy = false;
  String? _error;
  String? _notice;
  String? _sessionId;

  @override
  void initState() {
    super.initState();
    _sessionId = currentMemorySessionId;
    memoryScopeChanges.addListener(_checkScope);
    _request();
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

  bool get _current =>
      mounted &&
      widget.persona == currentMemoryPersona &&
      _sessionId == currentMemorySessionId;

  Future<void> _request({bool restore = false}) async {
    if (_busy || !_current) return;
    final item = _confirming;
    final owner = widget.persona;
    if (owner == null) {
      setState(() => _error = '等角色就绪后再查看归档。');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
      _confirming = null;
    });
    try {
      if (restore && item != null) {
        final result = await memoryArchiveRequest?.call({
          'action': 'restore',
          'personaId': owner,
          'id': item.id,
          'version': item.version,
          'confirm': 'restore-archive',
        });
        if (!_current) return;
        if (result == null) throw StateError('offline');
        if (result['restored'] == true) {
          widget.onRestored();
          _notice = '已恢复，原来的记录时间不变。';
        } else {
          _notice = '这条记忆的状态已变化，没有恢复。';
        }
        _pages.removeRange(1, _pages.length);
      }
      final result = await memoryArchiveRequest?.call({
        'action': 'list',
        'personaId': owner,
        'offset': _pages.last,
      });
      if (!_current) return;
      if (result == null || result['items'] is! List) {
        throw StateError('unavailable');
      }
      _items = (result['items'] as List).map(_parseItem).toList();
      _next = result['next'] as int?;
    } on Object {
      _error = restore && _notice == null
          ? '暂时无法确认恢复结果，请重新读取归档。'
          : '暂时读不到归档，请确认本机内核已连接。';
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final item = _confirming;
    final meta = ondraText(OndraType.meta, color: s.ink60, height: 1.55);
    return OndraDialog(
      title: item == null ? '记忆归档' : '恢复这条记忆？',
      width: 460,
      body: item == null
          ? '这里只显示当前角色不再主动提起的旧事。'
          : '恢复后，当前角色可以在聊到相关话题时再次想起它。原话和修改记录都会保留。',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (item != null)
            Text(
              item.text,
              style: ondraText(OndraType.control, color: s.ink, height: 1.55),
            )
          else if (_busy)
            Text('正在读取…', style: meta)
          else ...[
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(_notice!, style: meta),
              ),
            if (_error != null)
              Text(_error!, style: meta)
            else if (_items.isEmpty)
              Text('这里还没有归档记忆。', style: meta)
            else
              for (final row in _items) ...[
                if (row != _items.first)
                  Divider(height: 26, thickness: 1, color: s.lineFaint),
                _ArchiveRow(
                  row: row,
                  onRestore: () => setState(() => _confirming = row),
                ),
              ],
          ],
        ],
      ),
      actions: [
        if (item != null) ...[
          OndraDialogButton(
            label: '取消',
            closeAfter: false,
            onTap: () => setState(() => _confirming = null),
          ),
          OndraDialogButton(
            label: '确认恢复',
            filled: true,
            closeAfter: false,
            onTap: () => _request(restore: true),
          ),
        ] else ...[
          if (!_busy && _pages.length > 1)
            OndraDialogButton(
              label: '上一页',
              closeAfter: false,
              onTap: () {
                _pages.removeLast();
                _request();
              },
            ),
          if (!_busy && _error != null && widget.persona != null)
            OndraDialogButton(label: '重新读取', closeAfter: false, onTap: _request)
          else if (!_busy && _next != null)
            OndraDialogButton(
              label: '下一页',
              closeAfter: false,
              onTap: () {
                _pages.add(_next!);
                _request();
              },
            ),
          const OndraDialogButton(label: '关闭'),
        ],
      ],
    );
  }
}

class _ArchiveRow extends StatelessWidget {
  const _ArchiveRow({required this.row, required this.onRestore});
  final _ArchiveItem row;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final date = row.date;
    final meta = ondraText(OndraType.caption, color: s.ink60, height: 1.5);
    final canRestore = row.version != null && row.locked == null;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('${row.label}  ·  ${ondraDate(date)}', style: meta),
            ),
            if (canRestore)
              Text(
                '恢复',
                style: ondraText(
                  OndraType.body,
                  weight: OndraWeight.control,
                  color: OndraColor.accent,
                  height: 18 / 13,
                ),
              ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          row.text,
          style: ondraText(OndraType.control, color: s.ink, height: 1.55),
        ),
        if (row.locked != null) ...[
          const SizedBox(height: 4),
          Text(
            row.locked == 'past-emotion' ? '当时的心情，仅供回看。' : '这条记忆还需要核实，仅供回看。',
            style: meta,
          ),
        ],
      ],
    );
    // 一条归档只有一个动作（恢复）：整行可点，不再只让右侧小按钮响应。
    if (!canRestore) return body;
    return OndraPressable(
      onTap: onRestore,
      radius: OndraRadius.md,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: body,
      ),
    );
  }
}
