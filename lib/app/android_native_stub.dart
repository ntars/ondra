/// Web 兜底：没有原生通道，也没有文件系统。
Future<String?> androidNativeLibDir() async => null;
Future<bool> saveAndroidDocumentCopy(String sourcePath) async => false;

Future<List<String>> pickAndroidImages(int limit) async => const [];
Future<T?> importAndroidDocument<T>(
  List<String> extensions,
  Future<T> Function(String path) read,
) async => null;
Future<T?> importAndroidArchive<T>(Future<T> Function(String dir) read) async =>
    null;
Future<T?> exportAndroidDocument<T>(
  Future<({T result, String? path})> Function(String dir) write, {
  String archiveName = 'Ondra-export.zip',
}) async => null;
