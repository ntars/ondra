import 'i18n.dart';

/// 界面统一的日期、时间与数据量格式。
///
/// 之前同一份时间在不同页面有 `2026-12-10  20:25`、`12/10 20:25`、
/// `2026 年 12 月 10 日` 三套写法，字节数也有 `1.0 KB` / `1 KB` 两种口径。
/// 这里把它们收成唯一实现：
/// - 绝对时间：`yyyy-MM-dd  HH:mm`（日志/召回轮次需要秒时显式传 `seconds`）；
/// - 近两天：沿用「今天 / 昨天 HH:mm」的相对说法；
/// - 历史列表之外不出现 `M/D` 这类依赖地区习惯的写法；
/// - 字节：1024 进制、最多一位小数、整数不带 `.0`。
///
/// [ondraWhen] 与 [ondraRelative] 的 `now` 可注入，测试必须传入固定时刻，
/// 不读真实时钟、不依赖本机时区。
String _two(int v) => v.toString().padLeft(2, '0');

/// 只要时钟：`20:25`；日志轮次等需要秒级精度时传 `seconds: true`。
String ondraTime(DateTime at, {bool seconds = false}) {
  final hm = '${_two(at.hour)}:${_two(at.minute)}';
  return seconds ? '$hm:${_two(at.second)}' : hm;
}

/// 只有公历日期：`2026-12-10`。
String ondraDate(DateTime at) => '${at.year}-${_two(at.month)}-${_two(at.day)}';

/// 统一时间戳：`2026-12-10  20:25`（日期与时间之间两个空格，便于扫读）。
String ondraTimestamp(DateTime at, {bool seconds = false}) =>
    '${ondraDate(at)}  ${ondraTime(at, seconds: seconds)}';

/// 列表里的时间说法：今天 / 昨天给时刻，更早给统一日期。
String ondraWhen(DateTime at, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(ref.year, ref.month, ref.day);
  final diff = today.difference(day).inDays;
  final hm = ondraTime(at);
  final i18n = OndraI18n.instance;
  if (diff == 0) return i18n.tr('今天 $hm');
  if (diff == 1) return i18n.tr('昨天 $hm');
  return ondraDate(at);
}

/// 相对时间：刚刚 / N 分钟前 / N 小时前 / N 天前 / N 个月前 / N 年前。
String ondraRelative(DateTime at, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final diff = ref.difference(at);
  final i18n = OndraI18n.instance;
  if (diff.inMinutes < 1) return i18n.tr('刚刚');
  if (diff.inMinutes < 60) return i18n.tr('${diff.inMinutes} 分钟前');
  if (diff.inHours < 24) return i18n.tr('${diff.inHours} 小时前');
  if (diff.inDays < 30) return i18n.tr('${diff.inDays} 天前');
  if (diff.inDays < 365) return i18n.tr('${diff.inDays ~/ 30} 个月前');
  return i18n.tr('${diff.inDays ~/ 365} 年前');
}

/// 字节的人类读法：1024 进制、最多一位小数、整数不带 `.0`。
///
/// 用 KB / MB / GB 而不是 KiB：这是给人看「占了多少」的数字，和系统
/// 「存储空间」里的口径一致更重要。负值按 0 处理，不显示 `-1 B`。
String ondraBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${_trim(kb)} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${_trim(mb)} MB';
  return '${_trim(mb / 1024)} GB';
}

String _trim(double v) {
  final fixed = v.toStringAsFixed(1);
  return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
}
