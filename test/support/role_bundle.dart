import 'dart:convert';

import 'package:flutter/services.dart';

class RoleBundle extends CachingAssetBundle {
  RoleBundle(this.roles);
  final Map<String, String> roles;
  @override
  Future<ByteData> load(String key) async {
    String? data;
    if (key == 'assets/personas/index.json') {
      data = jsonEncode({
        'packs': roles.keys.toList(),
        'builtIn': roles.keys.toList(),
        'default': roles.keys.first,
      });
    }
    for (final entry in roles.entries) {
      final dir = 'assets/personas/${entry.key}';
      if (key == '$dir/meta.json') {
        data = jsonEncode({'slug': entry.key, 'name': entry.value});
      }
      if (key == '$dir/SKILL.md') {
        data = '# ${entry.value}\n\n${entry.value}的小档案';
      }
    }
    if (data == null) throw StateError('未声明的测试资源。');
    return ByteData.sublistView(utf8.encode(data));
  }
}
