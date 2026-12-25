import '../ondra-settings/ondra-persona/ui/persona_client.dart';

/// 正在切换时，配置里的目标与正在工作的角色不同，暂不读取任何一方的私有记忆。
String? get currentMemoryPersona =>
    personaClient.pendingPackChange || personaClient.packs.isEmpty
    ? null
    : personaClient.active.id;
