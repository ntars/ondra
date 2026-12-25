/// 记忆可见集的纯 SQL 片段（不依赖任何插件状态）。
///
/// 星图、状态面板与导入导出页共用同一份 SQL，避免跨模块复制后漂移。
library;

/// 记忆星图和分享选择器用同一可见集，排序、计数和截断都在筛选之后。
String activeMemorySql(String personaId) {
  final key = personaId.replaceAll("'", "''");
  return '''
select f.* from v_memory_active f join v_memory_owners o on o.id = f.id
where (o.owner_key = '$key' or (o.owner_key = '@public' and o.scope = 'public'))
''';
}

const memoryViewsSql = '''
select name from sqlite_master where type='view'
and name in ('v_memory_owners', 'v_memory_versions', 'v_memory_sources')
''';
