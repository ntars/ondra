import 'dart:io';

import 'home_dir.dart';

/// 数据维护类操作共用的离线判定与说明（宿主层能力，不属于任一插件）。
const maintenanceOfflineHint =
    '无法确认内核已完全停止，未操作活动数据。请退出内核后使用离线数据目录；当前 stop 接口不等待进程退出。';

/// 当前应用的数据根可能正在启动、重连或关闭，connected=false 并不是离线证明。
/// 在尚无等待式停机/独占租约的接口前，拒绝操作当前根；离线工具可注入已验证的状态。
/// 显式传入的其他目录用于离线迁移与隔离测试，不会调用 chatClient.stop()。
bool maintenanceDataIsOffline(String root) {
  // 不读取默认 HOME：测试和离线工具不得因为安全检查反而触碰真实数据。
  String canonical(String path) =>
      Directory(path).absolute.uri.normalizePath().path;
  return canonical(root) != canonical('$ondraUserHome/.ondra') &&
      !FileSystemEntity.isLinkSync(root);
}
