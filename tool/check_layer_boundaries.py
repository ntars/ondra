#!/usr/bin/env python3
"""分层边界门禁：守住 `design` / `app` / `plugins` 三层单向依赖。

声明来源：`docs/architecture.md` 第 2–3 节、`docs/api.md` 第 2 节、
`docs/naming.md` 第 2 节。此前这些边界只有文字，没有任何门禁保护，
于是 app→plugins、design→app 的反向依赖逐轮累积，形成双向编译环。

分层（自底向上，依赖只能指向下层）：

| 层 | 路径 | 允许依赖 | 禁止 |
|---|---|---|---|
| 表现层 | `lib/design/` | 本层、Flutter 包 | `lib/app/`、`lib/plugins/`、`dart:io`、`MethodChannel`、`Platform.is*` |
| 宿主层 | `lib/app/` | `lib/design/`、平台 IO、系统能力 | `lib/plugins/`（组合根除外） |
| 插件层 | `lib/plugins/` | `lib/app/`、`lib/design/`、本模块契约 | 跨模块 `*_io.dart`（白名单除外）、非 `_io` 文件里的 `Platform.is*` / `MethodChannel` |
| 组合根 | `lib/main.dart`、`lib/app/ondra_app.dart` | 全部层 | —— |

白名单是**按文件 + 按符号逐条登记并锁死条数**的既有例外，不是泛化放行；
新增一行违规必须先在本文档/架构说明里登记理由，再改白名单。
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIB = ROOT / "lib"
IMPORT_RE = re.compile(r"^\s*import\s+'([^']+)'", re.M)

# 组合根：装配各层，允许 import 全部层。
COMPOSITION_ROOTS = {
    "lib/main.dart",
    "lib/app/ondra_app.dart",
    # 兼容导出：i18n 真源已下沉到 design，这里只是旧路径的重导出。
    "lib/app/i18n.dart",
}

# design 层允许保留的两处纯展示平台判断（不涉及 IO、原生通道或业务状态）。
DESIGN_PLATFORM_ALLOW = {
    "lib/design/form_factor.dart",
    "lib/design/native_glass.dart",
}

# 插件 UI 层里以 Bridge 形态直接持有 MethodChannel 的既有实现。
PLUGIN_CHANNEL_ALLOW = {
    "lib/plugins/ondra-core/ondra-ui/ondra-desktop-pet/ui/pet_window.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-desktop-pet/ui/speech_bridge.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-chat/ui/speech_plan.dart",
}

# 跨模块仅允许依赖「共享契约层 / 壳层 / 投影客户端 / 明确的服务门面」。
# 门面按仓库相对路径逐条登记；新增门面必须先改 docs/architecture.md 再改这里。
PLUGIN_SHARED_FACADES = {
    "lib/plugins/ondra-core/ondra-ui/ondra-settings/ui/profile_config.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-settings/ui/notify.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-plugins/ui/profile_plugins.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-settings/ui/maintenance.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-backup/ui/backup_actions.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-chat/ui/relationship_builder.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-chat/ui/relationship_reading.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-chat/ui/role_inbox.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-developer/ui/inspection_views.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-settings/ondra-persona/ui/mobile_persona_avatar.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-status/ui/status_rail.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-developer/ui/inspection.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-memory/ui/memory_archive.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-settings/ui/settings_targets.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-status/ui/status_types.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-status/ui/status_source.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-chat/ui/message_bubble.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-plugins/ui/plugin_options.dart",
    "lib/plugins/ondra-core/ondra-ui/ondra-chat/ui/android_persona_switch.dart",
}


def rel(path: Path) -> str:
    return path.resolve().relative_to(ROOT.resolve()).as_posix()


def resolve_import(source: str, target: str) -> str | None:
    """按 Dart package URI 语义解析相对路径：`..` 最多回到 `lib/` 包根。"""
    if target.startswith("package:ondra/"):
        return "lib/" + target[len("package:ondra/") :]
    if target.startswith("dart:") or target.startswith("package:"):
        return None
    lib = (ROOT / "lib").resolve()
    parent = (ROOT / source).parent.resolve()
    depth = len(parent.relative_to(lib).parts) if parent.is_relative_to(lib) else 0
    ups = 0
    rest = target
    while rest.startswith("../"):
        ups += 1
        rest = rest[3:]
    base = parent
    for _ in range(min(ups, depth)):
        base = base.parent
    return (base / rest).resolve().relative_to(ROOT.resolve()).as_posix()


def check(files: dict[str, str]) -> list[str]:
    """输入为 `仓库相对路径 -> 源码`，返回违规清单。纯函数，便于负向自证。"""
    problems: list[str] = []
    for source, text in sorted(files.items()):
        if not source.endswith(".dart"):
            continue
        raw_imports = [m.group(1) for m in IMPORT_RE.finditer(text)]
        imports = [resolve_import(source, t) for t in raw_imports]
        imports = [t for t in imports if t]
        for raw, target in zip(raw_imports, imports):
            if raw.startswith(".") and not (ROOT / target).exists():
                problems.append(f"[import 目标不存在] {source} 的 {raw} 指向 {target}，但文件不存在")

        if source.startswith("lib/design/"):
            for target in imports:
                if target.startswith("lib/app/") or target.startswith("lib/plugins/"):
                    problems.append(f"[design→上层] {source} 不应 import {target}")
            for forbidden in ("import 'dart:io'", "MethodChannel(", "Platform.is"):
                if forbidden in text:
                    problems.append(f"[design→IO] {source} 不应出现 {forbidden}")
            if source not in DESIGN_PLATFORM_ALLOW:
                for forbidden in ("defaultTargetPlatform", "kIsWeb"):
                    if forbidden in text:
                        problems.append(f"[design→平台判定] {source} 应将 {forbidden} 收敛到 app 能力端口")

        if source.startswith("lib/app/") and source not in COMPOSITION_ROOTS:
            for target in imports:
                if target.startswith("lib/plugins/"):
                    problems.append(f"[app→plugins] {source} 不应 import {target}")
            if not source.endswith("_io.dart") and "MethodChannel(" in text:
                problems.append(f"[app→通道] {source} 的 MethodChannel 应收敛在 *_io.dart")

        if source.startswith("lib/plugins/ondra-core/ondra-ui/") and "/ui/" in source:
            module = source.split("/ondra-ui/", 1)[1].split("/", 1)[0]
            if module == "ui":
                continue  # 壳层（registry/chassis）是 UI 组合根，负责装配各页面。
            for target in imports:
                if "/ondra-ui/" not in target:
                    continue
                other = target.split("/ondra-ui/", 1)[1].split("/", 1)[0]
                if module == other:
                    continue
                if target.endswith("_io.dart"):
                    problems.append(f"[插件跨模块IO] {source} 不应 import {target}，请改依赖 contracts/ 纯契约")
                allowed = (
                    "/contracts/" in target
                    or "/ondra-ui/ui/" in target
                    or target.endswith("_client.dart")
                    or target in PLUGIN_SHARED_FACADES
                )
                if not allowed:
                    problems.append(f"[插件跨模块内部] {source} 不应 import {target}，请改依赖 contracts/、*_client.dart 或登记门面")
            if not source.endswith("_io.dart"):
                for forbidden in ("import 'dart:io'", "Process.run", "ondraSqliteCli", "Platform.is", "Platform.environment"):
                    if forbidden in text and source not in PLUGIN_CHANNEL_ALLOW:
                        problems.append(f"[插件→IO] {source} 的 {forbidden} 应收敛在 *_io.dart")
                if "MethodChannel(" in text and source not in PLUGIN_CHANNEL_ALLOW:
                    problems.append(f"[插件→通道] {source} 的 MethodChannel 应收敛在 *_io.dart 或 Bridge")
    return problems


def negative_self_test() -> None:
    """反证：故意放入 4 类违规，门禁必须逐条判红，防止门禁空转。"""
    synthetic = {
        "lib/design/bad.dart": "import 'dart:io';\nimport '../app/prefs.dart';\n",
        "lib/app/bad.dart": "import '../plugins/ondra-core/ondra-ui/ondra-chat/ui/chat_client.dart';\n",
        "lib/app/bad_channel.dart": "const MethodChannel('ondra/bad');\n",
        "lib/plugins/ondra-core/ondra-ui/ondra-chat/ui/bad.dart": "import '../../ondra-logs/ui/log_source_io.dart';\nimport '../../ondra-logs/ui/log_types.dart';\nimport 'dart:io';\n",
        "lib/plugins/ondra-core/ondra-ui/ondra-chat/ui/missing.dart": "import '../missing_file.dart';\n",
    }
    found = check(synthetic)
    expected = ("[design→上层]", "[design→IO]", "[app→plugins]", "[app→通道]", "[插件跨模块IO]", "[插件跨模块内部]", "[插件→IO]", "[import 目标不存在]")
    for tag in expected:
        if not any(tag in line for line in found):
            raise AssertionError(f"负向探针未判红：{tag}")


def main() -> int:
    negative_self_test()
    files = {rel(p): p.read_text(encoding="utf-8", errors="replace") for p in LIB.rglob("*.dart")}
    problems = check(files)
    if problems:
        print(f"FAIL 分层边界门禁（{len(problems)} 处违规）")
        for line in problems:
            print(f"  · {line}")
        return 1
    print(
        f"OK 分层边界门禁通过（{len(files)} 个 Dart 文件；"
        f"design 纯表现层 / app 不反向依赖 plugins / 插件跨模块只依赖契约与门面，含负向探针）"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
