import 'package:flutter/foundation.dart' show Listenable, kIsWeb;

import '../ondra-chat/ui/chat_client.dart';
import '../ondra-settings/ondra-persona/ui/persona_client.dart';

final memoryScopeChanges = Listenable.merge([foregroundHistory, personaClient]);

/// During startup and restore the saved preference may name a different role
/// from the one that owns the session. Wait for the actual chat binding.
String? get currentMemoryPersona {
  if (personaClient.pendingPackChange || personaClient.packs.isEmpty) return null;
  return kIsWeb ? personaClient.chatPersona.id : chatClient.historyPersonaId;
}

/// 当前角色正在进行的会话 id；未连接时为空，时间线只按角色过滤并明确提示。
String? get currentMemorySessionId => chatClient.sessionId;
