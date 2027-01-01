#!/usr/bin/env python3
"""Dart 侧表访问门禁（判据 4 / §6.1.4）。

手册把 Dart 层的访问方式定成**只读视图**：读走 `v_*`，不直读基表，也不直写基表。
`check_layout.py` 与 Flutter 测试都查不出「某个页面偷偷 `select * from memory_fact`」，
所以单独一个门禁。

三条规则：

1. **读基表**：`from memory_xxx` / `join memory_xxx` 里 `memory_xxx` 不是 `v_` 开头的视图 → FAIL。
2. **写基表**：`insert into memory_xxx` / `update memory_xxx` / `delete from memory_xxx` → FAIL，
   除非命中下面的 `WRITE_EXEMPT`。
3. **视图名拼错**：`from v_*` 必须指向已登记的运行时视图。

### 为什么写侧有豁免

备份导入器（`ondra-transfer/ui/transfer_engine_io.dart`）要把外部备份**写回**库，
它天然是写基表的；把它也挡掉，导入功能直接没有落点。这是唯一豁免，理由写在这里而不是
藏在代码注释里：导入是「从备份恢复」，不参与运行时记忆读写，也不受投影约束。
新增豁免必须同时说明为什么不能改走 Node 侧。
"""
from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
LIB = ROOT / 'lib'

# `v_fact_all` / `v_raw_all` / `v_clue` 不带 `memory_` 前缀，正则必须覆盖所有表名。
READ_RE = re.compile(r'\b(?:from|join)\s+([a-z][a-z0-9_]*)\b', re.I)
WRITE_RE = re.compile(r'\b(?:insert\s+into|update|delete\s+from)\s+(memory_[a-z_]+)\b', re.I)

# (文件相对路径, 允许写的表)：只给导入器。
WRITE_EXEMPT = {
    ('lib/plugins/ondra-core/ondra-ui/ondra-transfer/ui/transfer_engine_io.dart', 'memory_fact'),
    ('lib/plugins/ondra-core/ondra-ui/ondra-transfer/ui/transfer_engine_io.dart', 'memory_link'),
}

# 生产库的只读投影。恢复用的写入口由 check_write_owners 单独限制为导入器。
# 不带 `memory_` 前缀的基表：靠前缀规则拦不住，必须显式列。
# 加新表进这里的同时要给它建 `v_*` 视图，否则界面没有合规入口。
EXTRA_BASE_TABLES = {
    'emotion_state',
    'relationship',
    'relationship_log',
    'relationship_quota',
}
KNOWN_VIEWS = {
    'v_memory_active',
    'v_memory_owners',
    'v_memory_versions',
    'v_memory_sources',
    'v_memory_pools',
    'v_promise_deadlines',
    'v_emotion_current',
    'v_stats',
    'v_clue',
    'v_raw_all',
    'v_fact_all',
    'v_link_all',
    'v_relationship',
    'v_event_members',
    'v_event_member_annotations',
}


def main() -> int:
    failures: list[str] = []
    reads = 0
    writes = 0
    for p in sorted(LIB.rglob('*.dart')):
        try:
            text = p.read_text(encoding='utf-8')
        except (UnicodeDecodeError, OSError):
            continue
        rel = p.relative_to(ROOT).as_posix()
        for n, line in enumerate(text.split('\n'), 1):
            stripped = line.strip()
            if stripped.startswith(('//', '///', '*')):
                continue
            for table in READ_RE.findall(line):
                low = table.lower()
                if low.startswith('v_'):
                    reads += 1
                    if low not in KNOWN_VIEWS:
                        failures.append(f'FAIL {rel}:{n} 读了不存在的视图 `{low}`')
                    continue
                if low.startswith('memory_') or low in EXTRA_BASE_TABLES:
                    failures.append(f'FAIL {rel}:{n} Dart 直读基表 `{low}`（应走 v_* 视图）')
            for table in WRITE_RE.findall(line):
                writes += 1
                if (rel, table) not in WRITE_EXEMPT:
                    failures.append(f'FAIL {rel}:{n} Dart 直写基表 `{table}`（唯一豁免是备份导入器）')
    schema = ROOT / 'plugin-profile/node_modules/@ondra/cordis-plugin-ondra-memory-core/lib/schema.js'
    if not schema.exists():
        failures.append(f'FAIL 找不到记忆视图 DDL：{schema.relative_to(ROOT)}')
    else:
        text = schema.read_text(encoding='utf-8')
        for view in ('v_event_members', 'v_event_member_annotations'):
            if not re.search(r'CREATE\s+VIEW\s+IF\s+NOT\s+EXISTS\s+' + view + r'\b', text):
                failures.append(f'FAIL memory-core schema 缺少只读视图 {view}')
        if not re.search(
            r'CREATE\s+VIEW\s+IF\s+NOT\s+EXISTS\s+v_event_members\b[\s\S]{0,400}?\bis_primary\b',
            text,
        ):
            failures.append('FAIL v_event_members 未透出主事件标记 is_primary（多事件归属契约）')

    if failures:
        for line in failures:
            print(line)
        print(f'Dart 表访问门禁：{len(failures)} 处 FAIL')
        return 1
    print(f'OK Dart 只读视图：{reads} 处读取全部走 v_*，{writes} 处写入全部命中导入器豁免；事件成员视图投影在位')
    return 0


if __name__ == '__main__':
    sys.exit(main())
