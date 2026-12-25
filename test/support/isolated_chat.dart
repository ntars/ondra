import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_history_stub.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/ondra-chat/ui/speech_plan.dart';

/// 偏好目录和聊天历史是两套存储。模拟收发的测试只使用内存记录，
/// 需要验证重启和落盘的场景另行注入临时目录里的历史文件。
ChatClient isolatedChat({
  DshTransport? transport,
  SpeechSink? speaker,
  bool speakReplies = false,
}) {
  final client = ChatClient(
    transport: transport,
    speaker: speaker,
    speakReplies: speakReplies,
    history: MemoryChatHistoryStore(),
  );
  addTearDown(client.dispose);
  return client;
}
