/// 兼容导出：i18n 的真实归属是 `lib/design/i18n.dart`。
///
/// 设计层（主题、页框、基元）需要直接读取翻译函数，所以把语言包放在
/// design 层；旧调用方继续经 `app/i18n.dart` 导入，无需改动。
library;

export '../design/i18n.dart';
