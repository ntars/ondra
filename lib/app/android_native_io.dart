import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart' show ZipFileEncoder;

import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;
import 'package:path_provider/path_provider.dart';

const MethodChannel _channel = MethodChannel('ondra/native');
const _documents = MethodChannel('ondra/documents');
const _readings = MethodChannel('ondra/readings');

/// 当前安卓壳通过后台队列读 SQLite。旧壳或系统 SQLite 不支持视图时沿用随包工具。
Future<List<Map<String, dynamic>>?> tryAndroidReadings(
  String path,
  String sql,
) async {
  try {
    final rows = await _readings.invokeListMethod<Map>('select', {
      'path': path,
      'sql': sql,
    });
    return rows
        ?.map((row) => row.cast<String, dynamic>())
        .toList(growable: false);
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

/// 选择的图片在私有缓存中保留到下次清理，以便排队和失败重发。
Future<List<String>> pickAndroidImages(int limit) async =>
    await _documents.invokeListMethod<String>('pick', {
      'images': true,
      'limit': limit,
    }) ??
    const [];

/// 系统选择器提供的是 URI。导入器只在本次操作中使用缓存副本。
Future<T?> importAndroidDocument<T>(
  List<String> extensions,
  Future<T> Function(String path) read,
) async {
  final paths = await _documents.invokeListMethod<String>('pick');
  if (paths == null || paths.isEmpty) return null;
  final file = File(paths.single);
  try {
    if (!extensions.any((ext) => file.path.toLowerCase().endsWith('.$ext'))) {
      throw PlatformException(
        code: 'type',
        message: '请选择 ${extensions.join(' / ')} 文件',
      );
    }
    return await read(file.path);
  } finally {
    if (await file.exists()) await file.delete();
  }
}

/// 已在原生后台线程限量解压和校验，只让业务层处理自己支持的目录结构。
Future<T?> importAndroidArchive<T>(Future<T> Function(String dir) read) async {
  final paths = await _documents.invokeListMethod<String>('pick', {
    'archive': true,
  });
  if (paths == null || paths.isEmpty) return null;
  final folder = Directory(paths.single);
  final cache = await getTemporaryDirectory();
  if (!folder.path.startsWith('${cache.path}/ondra-picked/') ||
      !folder.path.endsWith('/contents')) {
    throw const FormatException('无法确认导入目录。');
  }
  try {
    return await read(folder.path);
  } finally {
    if (await folder.exists()) await folder.delete(recursive: true);
  }
}

/// 系统选择器只接受缓存目录中的文件。另存副本时保留应用内的原件。
Future<bool> saveAndroidDocumentCopy(String sourcePath) async {
  final source = File(sourcePath);
  final saved = await exportAndroidDocument((dir) async {
    final copy = await source.copy('$dir/${source.uri.pathSegments.last}');
    return (result: true, path: copy.path);
  });
  return saved == true;
}

Future<void> _zip(String path, String target) => Isolate.run(
  () => ZipFileEncoder().zipDirectory(
    Directory(path),
    filename: target,
    followLinks: false,
  ),
);

/// 先由原有导出器写完并校验，再交给 Android 的“另存为”。
Future<T?> exportAndroidDocument<T>(
  Future<({T result, String? path})> Function(String dir) write, {
  String archiveName = 'Ondra-export.zip',
}) async {
  final dir = await (await getTemporaryDirectory()).createTemp('ondra-export-');
  try {
    final stage = await Directory('${dir.path}/contents').create();
    final output = await write(stage.path);
    if (output.path case final path?) {
      final directory = await Directory(path).exists();
      final target = directory ? '${dir.path}/$archiveName' : path;
      if (directory) await _zip(path, target);
      final saved = await _documents.invokeMethod<bool>('save', {
        'path': target,
        if (directory) 'archive': true,
      });
      if (saved != true) return null;
    }
    return output.result;
  } finally {
    await dir.delete(recursive: true);
  }
}

/// 应用的 nativeLibraryDir（APK jniLibs 提取目录）。
/// 非 Android 或通道不可用（应用壳没接）时返回 null。
Future<String?> androidNativeLibDir() async {
  try {
    return await _channel.invokeMethod<String>('nativeLibraryDir');
  } catch (_) {
    // 通道没接（旧壳 / Web 构建误入）：如实返回 null，调用方按
    // 「没有运行时」处理并提示。
    return null;
  }
}
