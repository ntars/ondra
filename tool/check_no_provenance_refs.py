#!/usr/bin/env python3
"""来源署名与历史措辞门禁：禁止 UI 代码、注释与文档出现外部产品/参考来源表述。

规则：
1. 禁止出现「小米互联 / 小爱同学 / 米家 / MIUI / miclaw / 参考应用 / 参考实现 /
   复刻 / 照搬 / 借鉴 / open-claude-ui / 原实现」等来源或历史复刻表述。
2. 字体法定署名例外（MiSans 许可要求的版权声明）只允许出现在
   `assets/fonts/LICENSE-MiSans.txt`、`assets/fonts/FONT-SOURCE.txt`、
   `THIRD-PARTY.md` 的版权方行、设置页「关于」的字体版权行与字体许可门禁中。
3. 产品功能词（`【接话参考】`、`参考音频`、`仅供参考`、`API 与模块参考`）
   是业务语义，不属于来源表述。
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

SOURCE_PATTERNS = [
    r"小米互联", r"小米互传", r"超级小爱", r"小爱同学", r"米家",
    r"miclaw", r"open-claude-ui", r"参考应用", r"参考实现",
    r"对齐参考", r"取自参考", r"复刻", r"照搬", r"借鉴", r"原实现",
]
BRAND_PATTERN = re.compile(r"小米|小爱|Xiaomi|MIUI", re.I)
SOURCE_RE = re.compile("|".join(SOURCE_PATTERNS), re.I)

# 法定字体署名允许的精确位置（按路径后缀 + 行内关键词双重约束）。
FONT_LICENSE_SUFFIXES = (
    "assets/fonts/LICENSE-MiSans.txt",
    "assets/fonts/FONT-SOURCE.txt",
)
FONT_LICENSE_LINE_OK = re.compile(
    r"版权方：小米科技|Copyright.*Xiaomi|MiSans.*Xiaomi|LICENSE-MiSans|"
    r"界面字体为 MiSans|本《MiSans字体|称“小米”|小米授权|小米的知识产品|"
    r"小米的商业秘密|小米不授予|小米随时|小米均有权|小米与您|与小米就|"
    r"Agreement.*Xiaomi|“Xiaomi”|Xiaomi Inc|MiSans字体软件及其所包含",
    re.I,
)

SKIP_DIRS = {".git", "node_modules", "build", ".dart_tool"}
SKIP_SUFFIXES = {
    ".png", ".jpg", ".jpeg", ".gif", ".webp", ".ttf", ".otf", ".wasm",
    ".zip", ".tgz", ".DS_Store", ".pyc", ".pdf", ".ico", ".icns", ".so",
}


def is_text_file(path: Path) -> bool:
    rel = path.relative_to(ROOT).as_posix()
    if any(part in SKIP_DIRS for part in rel.split("/")):
        return False
    if path.suffix.lower() in SKIP_SUFFIXES:
        return False
    try:
        path.read_text(encoding="utf-8")
        return True
    except (UnicodeDecodeError, OSError):
        return False


def check_text(rel: str, line: str) -> str | None:
    if rel == "tool/check_no_provenance_refs.py":
        return None  # 门禁自身必须写出被禁词
    if rel.endswith(FONT_LICENSE_SUFFIXES):
        return None  # 字体许可全文是法定署名
    if "base64," in line and len(line) > 500:
        return None  # 内联图片数据里的偶然字节序列
    if SOURCE_RE.search(line):
        return f"[来源表述] {rel}: {line.strip()[:160]}"
    if BRAND_PATTERN.search(line):
        if rel.endswith(FONT_LICENSE_SUFFIXES) and FONT_LICENSE_LINE_OK.search(line):
            return None
        if FONT_LICENSE_LINE_OK.search(line) and (
            rel.endswith("THIRD-PARTY.md")
            or rel.endswith("tool/check_misans_font.py")
            or rel.endswith("ondra-settings/ui/console_sheet.dart")
        ):
            return None
        return f"[品牌残留] {rel}: {line.strip()[:160]}"
    return None


def negative_self_test() -> None:
    samples = [
        ("lib/design/glyph.dart", "/// 图标来自「小米互联服务」"),
        ("lib/design/motion.dart", "/// 出处：open-claude-ui"),
        ("docs/architecture.md", "按参考实现逐项对齐"),
        ("lib/app/demo.dart", "const brand = '小爱同学';"),
    ]
    for rel, line in samples:
        assert check_text(rel, line), f"负向探针未判红：{rel} / {line}"


def main() -> int:
    negative_self_test()
    files = [p for p in ROOT.rglob("*") if p.is_file() and is_text_file(p)]
    problems: list[str] = []
    for path in sorted(files):
        if path.stat().st_size > 3_000_000:
            continue
        rel = path.relative_to(ROOT).as_posix()
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            issue = check_text(rel, line)
            if issue:
                problems.append(issue.replace(f"{rel}:", f"{rel}:{number}:", 1))
    if problems:
        print(f"FAIL 来源与历史措辞门禁（{len(problems)} 处）")
        for line in problems:
            print(f"  · {line}")
        return 1
    print(f"OK 来源与历史措辞门禁通过（扫描 {len(files)} 个文本文件，含负向探针；字体法定署名例外）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
