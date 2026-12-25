import 'dart:convert';
import 'dart:io';

import '../chat_client.dart';

/// The prompt is atomic. Do not silently drop an unreadable image or move it
/// from the submission it accompanied to the end of another caption.
Future<List<Map<String, dynamic>>> promptBlocks(
  List<SendDraft> messages, {
  required bool local,
  required bool Function() stopped,
}) async {
  final blocks = <Map<String, dynamic>>[];
  final invalid = <String>[];
  for (final message in messages) {
    // A remote host may not have Ondra's projection plugin. Give adjacent
    // text messages their separator here without sending local metadata.
    final separate =
        !local &&
        message.text.isNotEmpty &&
        blocks.lastOrNull?['type'] == 'text';
    blocks.add({
      'type': 'text',
      'text': separate ? '\n${message.text}' : message.text,
      if (local && message.sentAt != null) 'ondraSentAt': message.sentAt,
    });
    for (final attachment in message.attachments) {
      if (stopped()) return const [];
      final mime = attachment.mimeType;
      if (mime == null) {
        invalid.add('${attachment.name}（不支持的附件类型）');
        continue;
      }
      try {
        final bytes = await File(attachment.path).readAsBytes();
        if (stopped()) return const [];
        if (bytes.isEmpty) {
          invalid.add('${attachment.name}（空文件）');
          continue;
        }
        blocks.add({
          'type': 'image',
          'data': base64Encode(bytes),
          'mimeType': mime,
          if (local) 'name': attachment.name,
        });
      } on FileSystemException {
        invalid.add('${attachment.name}（无法读取）');
      }
    }
  }
  if (invalid.isNotEmpty) {
    throw StateError('附件发送失败：${invalid.join('、')}');
  }
  return blocks;
}
