import 'package:flutter/foundation.dart';

import '../../../../../app/background_startup.dart';
import '../../../../../app/data_maintenance.dart';
import '../../../../../app/i18n.dart';
import '../../ondra-settings/ondra-persona/ui/persona_client.dart';
import '../../ondra-settings/ondra-persona/ui/persona_model.dart';
import 'chat_client.dart';

/// 轮盘只提交停稳后的选择。切换跨越键盘、页面和头像组件的生命周期。
class AndroidPersonaSwitch extends ChangeNotifier {
  OndraPersona? _target;
  String? _attempt;

  OndraPersona? get target => _target;
  bool get pending => _target != null;
  bool get superseded => pending && _attempt != _target!.id;
  bool get waitingForHistory =>
      superseded || (pending && personaClient.chatPersona.id != _target!.id);

  /// 第一位调用者负责整个切换过程及最终提示。之后的选择只更新目标，
  /// 不并发写 profile，也不打断备份、资料迁移或正在生成的回复。
  Future<String?> select(OndraPersona next) async {
    if (chatClient.busy) return '请等当前回复结束后再切换角色';
    if (pending) {
      if (_target!.id == next.id) return null;
      _target = next;
      if (chatClient.connecting) {
        // 即使马上选回同一个角色，也不能复用这次被取消的握手。
        _attempt = null;
        chatClient.stop();
      }
      notifyListeners();
      return null;
    }
    if (mobileStartupPending.value ||
        dataMaintenance.locked ||
        personaClient.loading ||
        personaClient.selecting) {
      return '正在准备对话，请稍后再切换角色';
    }

    _target = next;
    notifyListeners();
    try {
      String? error;
      do {
        // 每轮都经过既有的 closeTransport 屏障，等旧进程释放会话库。
        error = await dataMaintenance.run(() async {
          do {
            final id = _attempt = _target!.id;
            if (id == personaClient.active.id &&
                personaClient.pendingPackChange) {
              // 快速切回已绑定的角色时，bindChat 不会再次通知。
              notifyListeners();
              return null;
            }
            final saved = await personaClient.switchTo(id);
            if (!superseded && !saved.ok) return saved.message;
          } while (superseded);
          return null;
        });
      } while (superseded);
      if (error != null) return error;
      if (personaClient.chatPersona.id != _target!.id) {
        return '切换未完成，请稍后重试';
      }
      if (!chatClient.connected) {
        return t('已切换到{name}，暂时无法连接', {'name': _target!.name});
      }
      return null;
    } catch (_) {
      return '切换未完成，请稍后重试';
    } finally {
      _target = null;
      _attempt = null;
      notifyListeners();
    }
  }
}

final androidPersonaSwitch = AndroidPersonaSwitch();
