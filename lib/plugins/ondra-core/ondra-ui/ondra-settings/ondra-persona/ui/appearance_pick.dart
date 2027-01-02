/// 外观封面 / 聊天背景的选图，按平台条件导出。
///
/// 安卓走系统文档选择器（`ondra/documents` 的图片分支），桌面走各自的原生
/// 文件面板；浏览器没有可写文件系统，导出为空实现。选图只取一张，读回统一
/// 编码为 PNG 字节，交给外观存储做指纹校验。
library;

export 'appearance_pick_stub.dart'
    if (dart.library.io) 'appearance_pick_io.dart';
