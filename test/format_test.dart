import 'package:flutter_test/flutter_test.dart';
import 'package:ondra/design/format.dart';
import 'package:ondra/plugins/ondra-core/ondra-ui/contracts/backup_model.dart';

/// 日期、时间与字节数格式的唯一实现回归。
///
/// 所有用例都用固定的本地 DateTime 与注入的 now，不读真实时钟、
/// 不依赖运行机器的时区（CI 的 UTC 与本机的东八区必须得到同一串字）。
void main() {
  test('绝对日期与时间统一为 yyyy-MM-dd HH:mm，日志按需带秒', () {
    final at = DateTime(2026, 12, 10, 20, 25, 7);
    expect(ondraTime(at), '20:25');
    expect(ondraTime(at, seconds: true), '20:25:07');
    expect(ondraDate(at), '2026-12-10');
    expect(ondraTimestamp(at), '2026-12-10  20:25');
    expect(ondraTimestamp(at, seconds: true), '2026-12-10  20:25:07');
  });

  test('列表相对日期只对今天/昨天保留口语，更早统一 ISO 日期', () {
    final now = DateTime(2026, 12, 10, 21, 0);
    expect(ondraWhen(DateTime(2026, 12, 10, 9, 5), now: now), '今天 09:05');
    expect(ondraWhen(DateTime(2026, 12, 9, 23, 59), now: now), '昨天 23:59');
    expect(ondraWhen(DateTime(2026, 12, 8, 18, 0), now: now), '2026-12-08');
  });

  test('相对时间在固定 now 下可复现', () {
    final now = DateTime(2026, 12, 10, 20, 0);
    String ago(Duration d) => ondraRelative(now.subtract(d), now: now);
    expect(ago(const Duration(seconds: 20)), '刚刚');
    expect(ago(const Duration(minutes: 5)), '5 分钟前');
    expect(ago(const Duration(hours: 2)), '2 小时前');
    expect(ago(const Duration(days: 3)), '3 天前');
    expect(ago(const Duration(days: 40)), '1 个月前');
    expect(ago(const Duration(days: 400)), '1 年前');
  });

  test('字节数统一按 1024 进制、最多一位小数，备份与状态共用同一实现', () {
    expect(ondraBytes(-1), '0 B');
    expect(ondraBytes(0), '0 B');
    expect(ondraBytes(1023), '1023 B');
    expect(ondraBytes(1024), '1 KB');
    expect(ondraBytes(1536), '1.5 KB');
    expect(ondraBytes(1024 * 1024), '1 MB');
    expect(ondraBytes(1536 * 1024), '1.5 MB');
    expect(ondraBytes(1024 * 1024 * 1024), '1 GB');
    for (final value in [0, 1536, 5 * 1024 * 1024]) {
      expect(backupBytes(value), ondraBytes(value));
    }
  });

  test('备份时间/日期走同一套格式函数', () {
    final now = DateTime(2026, 12, 10, 21, 0);
    final old = DateTime(2026, 12, 1, 8, 30);
    expect(backupWhen(old, now: now), '2026-12-01  08:30');
    expect(backupDay(old, now: now), '2026-12-01');
    expect(backupDay(DateTime(2026, 12, 10, 8, 0), now: now), '今天');
    expect(backupDay(DateTime(2026, 12, 9, 8, 0), now: now), '昨天');
  });
}
