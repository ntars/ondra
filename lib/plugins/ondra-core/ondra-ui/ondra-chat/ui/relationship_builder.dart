import 'package:flutter/widgets.dart';

import '../../../../../app/i18n.dart';
import '../../../../../app/kernel_status.dart';
import '../../ondra-settings/ondra-persona/ui/persona_client.dart';
import './chat_client.dart';
import './relationship_reading.dart';

extension RelationshipDisplay on RelationshipReading {
  String daysLabel(BuildContext context) => knownDays <= 0
      ? OndraI18nScope.translate(context, '今天开始记录')
      : OndraI18nScope.translate(context, '已记录 {n} 天', {'n': knownDays});
}

/// 聊天栏和状态面板常常同时可见。两处共用一份当前角色的读数，
/// 每次回复完成或重连只需启动一次 SQLite 查询。
class RelationshipBuilder extends StatelessWidget {
  const RelationshipBuilder({super.key, required this.builder});

  final Widget Function(BuildContext, RelationshipReading?, bool loaded)
  builder;

  static final _source = _RelationshipSource();

  /// 内核也会在一轮对话结束后异步写入关系，沿用同一份共享读数。
  static void refresh() => _source.refresh();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _source,
    builder: (context, _) => builder(context, _source.reading, _source.loaded),
  );
}

class _RelationshipSource extends ChangeNotifier {
  ChatClient? _client;
  RelationshipReading? reading;
  bool loaded = false;
  late bool _busy;
  late bool _connected;
  int _request = 0;

  void refresh() {
    if (hasListeners) _load();
  }

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (!first) return;
    personaClient.addListener(_onPersonaChanged);
    foregroundHistory.addListener(_bind);
    _bind();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners) return;
    personaClient.removeListener(_onPersonaChanged);
    foregroundHistory.removeListener(_bind);
    _client?.removeListener(_onChatChanged);
    _client = null;
    _request++;
    reading = null;
    loaded = false;
  }

  void _bind() {
    _client?.removeListener(_onChatChanged);
    _client = chatClient..addListener(_onChatChanged);
    _busy = chatClient.busy;
    _connected = chatClient.connected;
    reading = null;
    loaded = false;
    _load();
  }

  void _onChatChanged() {
    final completed = _busy && !chatClient.busy;
    final connected = !_connected && chatClient.connected;
    _busy = chatClient.busy;
    _connected = chatClient.connected;
    if (!kernelStatus.available && (completed || connected)) _load();
  }

  void _onPersonaChanged() {
    // 切换时先清空，两处都不能短暂显示上一个角色的数值。
    reading = null;
    loaded = false;
    notifyListeners();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    RelationshipReading? next;
    try {
      next = await relationshipLoader();
    } catch (_) {
      // 读数不可用时保持聊天可用。
    }
    if (!hasListeners || request != _request) return;
    reading = next;
    loaded = true;
    notifyListeners();
  }
}
