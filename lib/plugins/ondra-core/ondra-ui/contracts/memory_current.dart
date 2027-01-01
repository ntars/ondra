import 'package:flutter/foundation.dart' show ChangeNotifier, Listenable, kIsWeb;

import '../ondra-chat/ui/chat_client.dart';
import '../ondra-settings/ondra-persona/ui/persona_client.dart';

/// 记忆作用域变化：角色、前台会话客户端，以及当前会话 id。
///
/// 角色与前台客户端变化由 [foregroundHistory] / [personaClient] /
/// [foregroundChat] 触发；会话 id 变化（新建对话、清空历史、首次发送拿到会话）
/// 由监听当前 [ChatClient] 的通知并比较 [ChatClient.sessionId] 得到。
final Listenable memoryScopeChanges = _MemoryScopeChanges();

class _MemoryScopeChanges extends ChangeNotifier {
  _MemoryScopeChanges() {
    foregroundHistory.addListener(_notifyScope);
    personaClient.addListener(_notifyScope);
    foregroundChat.addListener(_bindChat);
    _bindChat();
  }

  ChatClient? _chat;
  String? _sessionId;

  void _bindChat() {
    final next = foregroundChat.value;
    if (identical(next, _chat)) return;
    _chat?.removeListener(_onChat);
    _chat = next;
    _sessionId = next.sessionId;
    next.addListener(_onChat);
    _notifyScope();
  }

  void _onChat() {
    final next = _chat?.sessionId;
    if (next == _sessionId) return;
    _sessionId = next;
    notifyListeners();
  }

  void _notifyScope() {
    _sessionId = _chat?.sessionId;
    notifyListeners();
  }
}

/// During startup and restore the saved preference may name a different role
/// from the one that owns the session. Wait for the actual chat binding.
String? get currentMemoryPersona {
  if (personaClient.pendingPackChange || personaClient.packs.isEmpty) return null;
  return kIsWeb ? personaClient.chatPersona.id : chatClient.historyPersonaId;
}

/// 当前角色正在进行的会话 id；未连接时为空，时间线只按角色过滤并明确提示。
String? get currentMemorySessionId => chatClient.sessionId;
