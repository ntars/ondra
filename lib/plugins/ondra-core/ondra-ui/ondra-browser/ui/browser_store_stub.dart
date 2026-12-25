/// Web 预览没有文件存储。null 表示未保存过，区别于用户保存的空数组。
/// [file] 与桌面实现同名同形（Web 忽略）：测试接缝只在 IO 端生效。
List<Map<String, String>>? loadBrowserSites({Object? file}) => null;

void saveBrowserSites(List<Map<String, String>> sites, {Object? file}) {}
