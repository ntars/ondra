#!/usr/bin/env python3
"""插件布局、元数据与清单一致门禁（手册 P3-04 / P3-06）。

扫描仓库的四类插件目录（`ondra-core/`、`ondra-extensions/`、`ondra-custom/`
以及内核 `dsh-base/`、宿主 `cordis/` 的 README），逐条判红：

1. **目录发现**：分类下带 `plugin.json`，或含 `src/` / `ui/` / `package.json`
   的目录都按插件目录处理；缺 `plugin.json` 直接报错（不再只扫 ondra-core）。
2. **元数据完整**：`plugin.json` 是合法对象，必填字段齐全且类型正确：
   `id / name / version / kind / layer / closable / owner / summary / provides / depends`。
3. **身份与分类**：`id == 目录名`；`layer` 与所在分类一致（core / extensions / custom）；
   `ondra-core` 不可关闭，`ondra-extensions` 可关闭；`kind` 只能是
   `implementation`（必须有 `src/` 或 `ui/`）或 `declaration`（不许有 `src/`）。
4. **README 完整**：每个插件目录与每个分类目录都要有非空 README（以 `#` 标题开头）。
5. **LAYOUT 一致**：磁盘插件都在 `lib/plugins/LAYOUT.md` 里被提到；LAYOUT 里出现的
   `ondra-*` 插件名不能是幽灵条目；分类的「当前为空」不能与真实目录矛盾；
   LAYOUT 里的插件总数、src 数量、manifest 条数与磁盘一致；设置第 2 类必须是
   「模型连接」而不是旧的「通道接口」。
6. **manifest 同步**：`assets/plugins/manifest.json` 条目 id 唯一、字段齐全、group
   合法；framework/kernel 条目目录与 README 存在；core/extensions/custom 条目必须
   指向对应分类下真实存在的 `plugin.json`，名称、版本一致，描述以 `plugin.json`
   的 `summary` 开头；每个扩展插件都必须出现在清单里。

脚本自带正反自测：先在临时目录构造一份最小合规布局（必须通过），再逐项改坏
（缺 plugin.json / 缺 README / 缺字段 / id 不符 / kind 不符 / layer 不符 /
closable 不符 / 幽灵条目 / 计数漂移 / 空分类谎报 / 清单元数据不符 / 清单缺扩展 /
设置分类陈旧 / 分类 README 缺失）——每一项都必须判红，否则门禁自身失败。

退出码：全部一致 → 0；任一条不一致 → 1（并逐条打印）。
"""
from __future__ import annotations

import json
import os
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLUGINS = ROOT / "lib" / "plugins"
LAYOUT = PLUGINS / "LAYOUT.md"
MANIFEST = ROOT / "assets" / "plugins" / "manifest.json"

CATEGORY_RULES = {
    "ondra-core": {"layer": "core", "closable": False},
    "ondra-extensions": {"layer": "extensions", "closable": True},
    "ondra-custom": {"layer": "custom", "closable": True},
}
KERNEL_DIRS = ("dsh-base", "cordis")
NON_PLUGIN_DIRS = {"src", "ui", "lib", "contracts"}
REQUIRED_FIELDS = (
    "id",
    "name",
    "version",
    "kind",
    "layer",
    "closable",
    "owner",
    "summary",
    "provides",
    "depends",
)
STRING_FIELDS = ("id", "name", "version", "kind", "layer", "owner", "summary")
LIST_FIELDS = ("provides", "depends")
MANIFEST_REQUIRED = (
    "id",
    "name",
    "version",
    "kind",
    "group",
    "layer",
    "builtIn",
    "enabled",
    "glyph",
    "desc",
)
MANIFEST_GROUPS = {"framework", "core", "kernel", "extensions", "custom"}
GROUP_FOR_CATEGORY = {
    "ondra-core": "core",
    "ondra-extensions": "extensions",
    "ondra-custom": "custom",
}

# 分类目录：树的组织者，不是插件。
CATEGORY_NAMES = {
    "ondra-core",
    "ondra-extensions",
    "dsh-base",
    "ondra-custom",
    "ondra-ui",
    # 容器目录：自己不是插件，子插件（log-dialog / log-plugin / log-system）在里面。
    "ondra-logs",
}
# 文档里明确写了「已删除」、但为了说清「为什么删」而保留在正文里的名字。
DELETED_NAMES = {"ondra-flutter", "ondra-knowledge", "ondra-xxx", "ondra-breath"}


def _read_json(path: Path, problems: list[str], label: str) -> dict:
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        problems.append(f"[清单解析失败] {label}: {error}")
        return {}
    if not isinstance(doc, dict):
        problems.append(f"[清单格式错误] {label} 顶层必须是对象")
        return {}
    return doc


def discover_plugins(plugins_root: Path, problems: list[str]) -> dict[str, dict]:
    """四类插件目录下的候选插件 → 元数据。"""
    found: dict[str, dict] = {}
    for category in CATEGORY_RULES:
        base = plugins_root / category
        if not base.is_dir():
            problems.append(f"[分类缺失] 找不到插件分类目录 `{category}/`")
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(d for d in dirnames if d not in NON_PLUGIN_DIRS)
            here = Path(dirpath)
            if here == base:
                continue
            has_plugin_json = "plugin.json" in filenames
            # 容器目录（如 ondra-logs）自身没有 plugin.json，但下面挂着带
            # plugin.json 的子插件；它是组织者，不是插件。
            child_plugins = any(
                child.is_dir()
                and child.name not in NON_PLUGIN_DIRS
                and (child / "plugin.json").exists()
                for child in here.iterdir()
            )
            looks_like = (
                any((here / sub).is_dir() for sub in ("src", "ui"))
                or "package.json" in filenames
            )
            if not has_plugin_json and (child_plugins or not looks_like):
                continue
            name = here.name
            rel = here.relative_to(plugins_root).as_posix()
            if name in found:
                problems.append(
                    f"[重名插件] `{name}` 同时出现在 `{found[name]['rel']}` 与 `{rel}`"
                )
                continue
            manifest_path = here / "plugin.json"
            has_manifest = manifest_path.exists()
            doc: dict = {}
            if not has_manifest:
                problems.append(
                    f"[缺少 plugin.json] `{rel}` 有实现/包声明，却没有 plugin.json"
                )
            else:
                doc = _read_json(manifest_path, problems, f"{rel}/plugin.json")
            found[name] = {
                "name": name,
                "rel": rel,
                "dir": here,
                "category": category,
                "doc": doc,
                "has_manifest": has_manifest,
            }
    return found


def check_readme(directory: Path, rel: str, label: str, problems: list[str]) -> None:
    readme = directory / "README.md"
    if not readme.exists():
        problems.append(f"[缺少 README] `{rel}/README.md` 不存在（{label}）")
        return
    text = readme.read_text(encoding="utf-8", errors="replace").strip()
    if len(text) < 20:
        problems.append(f"[README 空] `{rel}/README.md` 内容过短（{len(text)} 字）")
    elif not text.startswith("#"):
        problems.append(f"[README 无标题] `{rel}/README.md` 应以 `#` 标题开头")


def check_plugin(info: dict, problems: list[str]) -> None:
    rel = info["rel"]
    name = info["name"]
    doc = info["doc"]
    category = info["category"]
    rules = CATEGORY_RULES[category]

    check_readme(info["dir"], rel, f"插件 `{name}`", problems)
    if not info["has_manifest"]:
        return

    missing = [field for field in REQUIRED_FIELDS if field not in doc]
    if missing:
        problems.append(
            f"[字段缺失] `{rel}/plugin.json` 缺 {', '.join(missing)}"
        )
    for field in STRING_FIELDS:
        if field in doc and (
            not isinstance(doc[field], str) or not doc[field].strip()
        ):
            problems.append(
                f"[字段类型] `{rel}/plugin.json` 的 `{field}` 必须是非空字符串"
            )
    if "closable" in doc and not isinstance(doc["closable"], bool):
        problems.append(f"[字段类型] `{rel}/plugin.json` 的 `closable` 必须是布尔值")
    for field in LIST_FIELDS:
        if field in doc and (
            not isinstance(doc[field], list)
            or not all(isinstance(item, str) and item.strip() for item in doc[field])
        ):
            problems.append(
                f"[字段类型] `{rel}/plugin.json` 的 `{field}` 必须是字符串数组"
            )

    if "id" in doc and doc.get("id") != name:
        problems.append(
            f"[id 不符] `{rel}/plugin.json` 的 id 是 `{doc.get('id')}`，与目录名 `{name}` 不一致"
        )

    kind = doc.get("kind")
    has_src = (info["dir"] / "src").is_dir()
    has_ui = (info["dir"] / "ui").is_dir()
    if kind is None:
        problems.append(
            f"[kind 缺失] `{rel}/plugin.json` 没有 kind 字段（implementation / declaration）"
        )
    elif kind == "implementation":
        if not has_src and not has_ui:
            problems.append(
                f"[kind 不符] `{name}` 标了 implementation，但既没有 src/ 也没有 ui/"
            )
    elif kind == "declaration":
        if has_src:
            problems.append(
                f"[kind 不符] `{name}` 标了 declaration，却有 src/ —— 手册 §2.2 R4 说声明型不许有逻辑"
            )
    else:
        problems.append(
            f"[kind 未知] `{name}` 的 kind=`{kind}`（只认 implementation / declaration）"
        )

    if "layer" in doc and doc.get("layer") != rules["layer"]:
        problems.append(
            f"[layer 不符] `{rel}` 在 {category}/ 下，layer 应为 `{rules['layer']}`，实际 `{doc.get('layer')}`"
        )
    if "closable" in doc and isinstance(doc.get("closable"), bool):
        if doc["closable"] is not rules["closable"]:
            problems.append(
                f"[closable 不符] `{rel}` 在 {category}/ 下，closable 应为 {rules['closable']}，实际 {doc['closable']}"
            )


def check_layout_document(
    plugins_root: Path,
    layout_text: str,
    plugins: dict[str, dict],
    manifest_entries: list[dict],
    problems: list[str],
) -> None:
    mentioned_ondra = set(re.findall(r"ondra-[a-z0-9-]+", layout_text))

    # 1. 磁盘上的插件都必须被 LAYOUT 提到（包括不带 ondra- 前缀的 aliases）。
    for name in sorted(plugins):
        token = re.compile(rf"(?<![A-Za-z0-9_-]){re.escape(name)}(?![A-Za-z0-9_-])")
        if token.search(layout_text) is None:
            problems.append(
                f"[清单缺项] 磁盘有插件目录 `{name}`，LAYOUT.md 里没有提到它"
            )

    # 2. 幽灵条目（白名单外的任何 ondra-* 都算不一致）。
    for name in sorted(mentioned_ondra - set(plugins)):
        if name in CATEGORY_NAMES or name in DELETED_NAMES:
            continue
        problems.append(
            f"[幽灵条目] LAYOUT.md 提到 `{name}`，但 lib/plugins/ 下没有这个插件目录"
        )

    # 3. 分类非空时不能还写「当前为空」。
    for category in CATEGORY_RULES:
        count = sum(1 for info in plugins.values() if info["category"] == category)
        if count > 0 and re.search(
            rf"{re.escape(category)}/[^\n]*当前为空", layout_text
        ):
            problems.append(
                f"[空分类不符] {category}/ 有 {count} 个插件，LAYOUT.md 仍写「当前为空」"
            )

    # 4. 数字与真实目录一致。
    actual_src = sum(
        1 for path in (plugins_root / "ondra-core").rglob("src") if path.is_dir()
    )
    src_match = re.search(
        r"find lib/plugins/ondra-core -type d -name src \| wc -l[^\n]*?（当前 (\d+)）",
        layout_text,
    )
    if src_match is None:
        problems.append(
            "[计数缺失] LAYOUT.md 缺少 `find lib/plugins/ondra-core -type d -name src | wc -l` 的当前计数"
        )
    elif int(src_match.group(1)) != actual_src:
        problems.append(
            f"[计数不符] LAYOUT.md 写 src 数量 {src_match.group(1)}，磁盘实际 {actual_src}"
        )

    manifest_match = re.search(
        r"界面侧的 (\d+) 条清单在 `assets/plugins/manifest\.json`", layout_text
    )
    if manifest_match is None:
        problems.append(
            "[计数缺失] LAYOUT.md 缺少 manifest 条数声明（`界面侧的 N 条清单在 assets/plugins/manifest.json`）"
        )
    elif int(manifest_match.group(1)) != len(manifest_entries):
        problems.append(
            f"[计数不符] LAYOUT.md 写 manifest {manifest_match.group(1)} 条，实际 {len(manifest_entries)} 条"
        )

    counts = {
        category: sum(1 for info in plugins.values() if info["category"] == category)
        for category in CATEGORY_RULES
    }
    total_match = re.search(
        r"当前共 (\d+) 个插件目录（ondra-core (\d+) / ondra-extensions (\d+) / ondra-custom (\d+)）",
        layout_text,
    )
    if total_match is None:
        problems.append(
            "[计数缺失] LAYOUT.md 缺少插件目录总数声明（`当前共 N 个插件目录（ondra-core X / ondra-extensions Y / ondra-custom Z）`）"
        )
    else:
        claimed = [int(total_match.group(i)) for i in range(1, 5)]
        actual = [len(plugins), counts["ondra-core"], counts["ondra-extensions"], counts["ondra-custom"]]
        if claimed != actual:
            problems.append(
                f"[计数不符] LAYOUT.md 写插件目录 {claimed[0]}（{claimed[1]}/{claimed[2]}/{claimed[3]}），"
                f"实际 {actual[0]}（{actual[1]}/{actual[2]}/{actual[3]}）"
            )

    # 5. 设置分类表：第 2 类当前是「模型连接」，不是旧「通道接口」。
    if "模型连接" not in layout_text:
        problems.append("[设置分类陈旧] LAYOUT.md 没有写当前设置第 2 类「模型连接」")
    if re.search(r"(?<!\d)2\s*通道接口", layout_text):
        problems.append(
            "[设置分类陈旧] LAYOUT.md 仍把设置第 2 类写成「通道接口」，实际为「模型连接」"
        )


def check_manifest(
    plugins_root: Path,
    manifest_path: Path,
    plugins: dict[str, dict],
    problems: list[str],
) -> list[dict]:
    if not manifest_path.exists():
        problems.append(f"[清单缺失] 找不到 `{manifest_path}`")
        return []
    raw = _read_json(manifest_path, problems, "assets/plugins/manifest.json")
    entries = raw.get("entries")
    if not isinstance(entries, list):
        problems.append("[清单格式错误] assets/plugins/manifest.json 缺 entries 数组")
        return []
    by_id = {info["name"]: info for info in plugins.values()}
    seen: set[str] = set()
    listed_extensions: set[str] = set()
    entries_out: list[dict] = []
    for index, entry in enumerate(entries):
        if not isinstance(entry, dict):
            problems.append(f"[清单格式错误] entries[{index}] 不是对象")
            continue
        entries_out.append(entry)
        missing = [field for field in MANIFEST_REQUIRED if field not in entry]
        if missing:
            problems.append(
                f"[清单字段缺失] entries[{index}] 缺 {', '.join(missing)}"
            )
        entry_id = entry.get("id")
        if not isinstance(entry_id, str) or not entry_id.strip():
            problems.append(f"[清单字段类型] entries[{index}] 的 id 必须是非空字符串")
            continue
        if entry_id in seen:
            problems.append(f"[清单重复] manifest 条目 id `{entry_id}` 重复")
            continue
        seen.add(entry_id)
        group = entry.get("group")
        if group not in MANIFEST_GROUPS:
            problems.append(
                f"[清单分组未知] `{entry_id}` 的 group=`{group}`（只认 {', '.join(sorted(MANIFEST_GROUPS))}）"
            )
            continue
        if group in ("framework", "kernel"):
            directory = "cordis" if group == "framework" else "dsh-base"
            base = plugins_root / directory
            if not base.is_dir():
                problems.append(
                    f"[清单幽灵] `{entry_id}` 指向的 `{directory}/` 目录不存在"
                )
            elif not (base / "README.md").exists():
                problems.append(
                    f"[分类 README 缺失] `{directory}/README.md` 不存在"
                )
            continue

        category = next(
            (cat for cat, expected in GROUP_FOR_CATEGORY.items() if expected == group),
            None,
        )
        info = by_id.get(entry_id)
        if info is None or info["category"] != category:
            problems.append(
                f"[清单幽灵] manifest 条目 `{entry_id}` 在 `{category}/` 下找不到对应 plugin.json"
            )
            continue
        doc = info["doc"]
        if entry.get("name") != doc.get("name"):
            problems.append(
                f"[清单元数据不符] manifest `{entry_id}` 名称 `{entry.get('name')}` != plugin.json `{doc.get('name')}`"
            )
        if entry.get("version") != doc.get("version"):
            problems.append(
                f"[清单元数据不符] manifest `{entry_id}` 版本 `{entry.get('version')}` != plugin.json `{doc.get('version')}`"
            )
        summary = doc.get("summary")
        desc = entry.get("desc")
        if not isinstance(desc, str) or not desc.strip() or "占位" in desc:
            problems.append(
                f"[清单描述空] manifest `{entry_id}` 的 desc 为空或仍是占位"
            )
        elif isinstance(summary, str) and summary and not desc.startswith(summary):
            problems.append(
                f"[清单元数据不符] manifest `{entry_id}` 描述未以 plugin.json summary 开头"
            )
        if group == "extensions":
            listed_extensions.add(entry_id)

    for info in sorted(plugins.values(), key=lambda item: item["name"]):
        if info["category"] == "ondra-extensions" and info["name"] not in listed_extensions:
            problems.append(
                f"[清单缺扩展] 扩展插件 `{info['name']}` 未出现在 assets/plugins/manifest.json"
            )
    return entries_out


def analyze(
    root: Path,
    plugins_root: Path | None = None,
    layout_path: Path | None = None,
    manifest_path: Path | None = None,
) -> tuple[list[str], dict]:
    plugins_root = plugins_root or (root / "lib" / "plugins")
    layout_path = layout_path or (plugins_root / "LAYOUT.md")
    manifest_path = manifest_path or (root / "assets" / "plugins" / "manifest.json")
    problems: list[str] = []

    for directory in (*CATEGORY_RULES, *KERNEL_DIRS):
        base = plugins_root / directory
        if not base.is_dir():
            problems.append(f"[分类缺失] 找不到目录 `{directory}/`")
            continue
        if not (base / "README.md").exists():
            problems.append(f"[分类 README 缺失] `{directory}/README.md` 不存在")
        else:
            check_readme(base, directory, f"分类 `{directory}`", problems)

    plugins = discover_plugins(plugins_root, problems)
    for info in sorted(plugins.values(), key=lambda item: item["name"]):
        check_plugin(info, problems)

    if not layout_path.exists():
        problems.append(f"[清单缺失] 找不到 `{layout_path}`")
        layout_text = ""
    else:
        layout_text = layout_path.read_text(encoding="utf-8")

    manifest_entries = check_manifest(plugins_root, manifest_path, plugins, problems)
    check_layout_document(
        plugins_root, layout_text, plugins, manifest_entries, problems
    )

    stats = {
        "plugins": len(plugins),
        "core": sum(1 for info in plugins.values() if info["category"] == "ondra-core"),
        "extensions": sum(
            1 for info in plugins.values() if info["category"] == "ondra-extensions"
        ),
        "custom": sum(
            1 for info in plugins.values() if info["category"] == "ondra-custom"
        ),
        "impl": sum(
            1 for info in plugins.values() if info["doc"].get("kind") == "implementation"
        ),
        "decl": sum(
            1 for info in plugins.values() if info["doc"].get("kind") == "declaration"
        ),
        "src": sum(
            1 for path in (plugins_root / "ondra-core").rglob("src") if path.is_dir()
        ),
        "manifest": len(manifest_entries),
    }
    return problems, stats


def _write_fixture(root: Path) -> None:
    plugins_root = root / "lib" / "plugins"
    for category in (*CATEGORY_RULES, *KERNEL_DIRS):
        base = plugins_root / category
        base.mkdir(parents=True, exist_ok=True)
        (base / "README.md").write_text(f"# {category}\n\n分类目录说明：这里的插件按分类归档，带 plugin.json 与 README。\n", encoding="utf-8")

    def plugin(rel: str, doc: dict, *, src: bool = False, ui: bool = False) -> None:
        directory = plugins_root / rel
        directory.mkdir(parents=True, exist_ok=True)
        (directory / "plugin.json").write_text(
            json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        (directory / "README.md").write_text(
            f"# {doc['id']}\n\n最小合规插件说明，覆盖职责与依赖。\n", encoding="utf-8"
        )
        if src:
            (directory / "src").mkdir()
            (directory / "src" / "index.ts").write_text("export {}\n", encoding="utf-8")
        if ui:
            (directory / "ui").mkdir()
            (directory / "ui" / "view.dart").write_text("// view\n", encoding="utf-8")

    ui_doc = {
        "id": "ondra-ui",
        "name": "UI 总层",
        "version": "0.1.0",
        "kind": "implementation",
        "layer": "core",
        "closable": False,
        "owner": "ondra-core",
        "summary": "三栏外壳与注册表",
        "provides": ["模块注册表"],
        "depends": [],
    }
    src_doc = {
        "id": "ondra-src",
        "name": "内核样例",
        "version": "0.1.0",
        "kind": "implementation",
        "layer": "core",
        "closable": False,
        "owner": "ondra-core",
        "summary": "内核侧样例插件",
        "provides": ["样例服务"],
        "depends": ["ondra-ui"],
    }
    ext_doc = {
        "id": "ondra-ext",
        "name": "扩展示例",
        "version": "0.1.0",
        "kind": "implementation",
        "layer": "extensions",
        "closable": True,
        "owner": "ondra-extensions",
        "summary": "可关闭的扩展示例",
        "provides": ["扩展能力"],
        "depends": ["ondra-ui"],
    }
    plugin("ondra-core/ondra-ui", ui_doc, ui=True)
    plugin("ondra-core/ondra-ui/ondra-src", src_doc, src=True)
    plugin("ondra-extensions/ondra-ext", ext_doc, ui=True)

    (plugins_root / "LAYOUT.md").write_text(
        """# 插件布局

```
ondra-core/ondra-ui/ondra-src/
ondra-extensions/ondra-ext/
ondra-custom/（当前为空）
```

当前共 3 个插件目录（ondra-core 2 / ondra-extensions 1 / ondra-custom 0）。
数不写在标题里：`find lib/plugins/ondra-core -type d -name src | wc -l`（当前 1）。
界面侧的 2 条清单在 `assets/plugins/manifest.json`（插件扩展页的数据源）。
设置面板 4 类，第 2 类是模型连接（不是通道接口）。
""",
        encoding="utf-8",
    )
    manifest = {
        "version": 2,
        "entries": [
            {
                "id": "ondra-ui",
                "name": ui_doc["name"],
                "version": ui_doc["version"],
                "kind": "core",
                "group": "core",
                "layer": "核心插件",
                "builtIn": True,
                "enabled": True,
                "glyph": "",
                "desc": ui_doc["summary"] + "。",
            },
            {
                "id": "ondra-ext",
                "name": ext_doc["name"],
                "version": ext_doc["version"],
                "kind": "plugin",
                "group": "extensions",
                "layer": "扩展插件",
                "builtIn": False,
                "enabled": True,
                "glyph": "",
                "desc": ext_doc["summary"] + "。",
            },
        ],
    }
    manifest_path = root / "assets" / "plugins" / "manifest.json"
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )


def _edit_json(path: Path, mutate) -> None:
    doc = json.loads(path.read_text(encoding="utf-8"))
    mutate(doc)
    path.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def negative_self_test() -> int:
    """正反自测：合规夹具必须通过；每项改坏都必须报红。"""
    probes = 0

    def run(mutate=None) -> list[str]:
        with tempfile.TemporaryDirectory(prefix="ondra-layout-") as tmp:
            root = Path(tmp)
            _write_fixture(root)
            if mutate is not None:
                mutate(root)
            problems, _ = analyze(root)
            return problems

    # 正向：最小合规布局必须零问题。
    positive = run()
    if positive:
        raise AssertionError(f"正向夹具误报：{positive}")
    probes += 1

    def expect(tag: str, mutate) -> None:
        nonlocal probes
        problems = run(mutate)
        if not any(tag in line for line in problems):
            raise AssertionError(
                f"负向探针未判红：期望 {tag}，实际 {problems}"
            )
        probes += 1

    expect(
        "[缺少 plugin.json]",
        lambda root: (root / "lib/plugins/ondra-core/ondra-ui/ondra-src/plugin.json").unlink(),
    )
    expect(
        "[缺少 README]",
        lambda root: (root / "lib/plugins/ondra-core/ondra-ui/README.md").unlink(),
    )
    expect(
        "[README 空]",
        lambda root: (root / "lib/plugins/ondra-core/ondra-ui/ondra-src/README.md").write_text(
            "# x\n", encoding="utf-8"
        ),
    )
    expect(
        "[分类 README 缺失]",
        lambda root: (root / "lib/plugins/ondra-custom/README.md").unlink(),
    )
    expect(
        "[字段缺失]",
        lambda root: _edit_json(
            root / "lib/plugins/ondra-extensions/ondra-ext/plugin.json",
            lambda doc: doc.pop("version"),
        ),
    )
    expect(
        "[id 不符]",
        lambda root: _edit_json(
            root / "lib/plugins/ondra-core/ondra-ui/ondra-src/plugin.json",
            lambda doc: doc.__setitem__("id", "ondra-wrong"),
        ),
    )
    expect(
        "[kind 不符]",
        lambda root: _edit_json(
            root / "lib/plugins/ondra-core/ondra-ui/ondra-src/plugin.json",
            lambda doc: doc.__setitem__("kind", "declaration"),
        ),
    )
    expect(
        "[layer 不符]",
        lambda root: _edit_json(
            root / "lib/plugins/ondra-extensions/ondra-ext/plugin.json",
            lambda doc: doc.__setitem__("layer", "core"),
        ),
    )
    expect(
        "[closable 不符]",
        lambda root: _edit_json(
            root / "lib/plugins/ondra-core/ondra-ui/plugin.json",
            lambda doc: doc.__setitem__("closable", True),
        ),
    )
    expect(
        "[清单缺项]",
        lambda root: (root / "lib/plugins/LAYOUT.md").write_text(
            (root / "lib/plugins/LAYOUT.md").read_text(encoding="utf-8").replace(
                "ondra-src", "ondra-removed"
            ),
            encoding="utf-8",
        ),
    )
    expect(
        "[幽灵条目]",
        lambda root: (root / "lib/plugins/LAYOUT.md").write_text(
            (root / "lib/plugins/LAYOUT.md").read_text(encoding="utf-8") + "\nondra-ghost\n",
            encoding="utf-8",
        ),
    )
    expect(
        "[计数不符]",
        lambda root: (root / "lib/plugins/LAYOUT.md").write_text(
            (root / "lib/plugins/LAYOUT.md").read_text(encoding="utf-8").replace(
                "当前共 3 个插件目录", "当前共 99 个插件目录"
            ),
            encoding="utf-8",
        ),
    )
    expect(
        "[空分类不符]",
        lambda root: (root / "lib/plugins/LAYOUT.md").write_text(
            (root / "lib/plugins/LAYOUT.md").read_text(encoding="utf-8").replace(
                "ondra-extensions/ondra-ext/", "ondra-extensions/ondra-ext/（当前为空）"
            ),
            encoding="utf-8",
        ),
    )
    expect(
        "[设置分类陈旧]",
        lambda root: (root / "lib/plugins/LAYOUT.md").write_text(
            (root / "lib/plugins/LAYOUT.md").read_text(encoding="utf-8").replace(
                "第 2 类是模型连接（不是通道接口）", "2 通道接口"
            ),
            encoding="utf-8",
        ),
    )
    expect(
        "[清单元数据不符]",
        lambda root: _edit_json(
            root / "assets/plugins/manifest.json",
            lambda doc: doc["entries"][0].__setitem__("name", "错名"),
        ),
    )
    expect(
        "[清单元数据不符]",
        lambda root: _edit_json(
            root / "assets/plugins/manifest.json",
            lambda doc: doc["entries"][0].__setitem__("version", "9.9.9"),
        ),
    )
    expect(
        "[清单元数据不符]",
        lambda root: _edit_json(
            root / "assets/plugins/manifest.json",
            lambda doc: doc["entries"][0].__setitem__("desc", "未对齐摘要"),
        ),
    )
    expect(
        "[清单缺扩展]",
        lambda root: _edit_json(
            root / "assets/plugins/manifest.json",
            lambda doc: doc.__setitem__("entries", doc["entries"][:1]),
        ),
    )
    expect(
        "[清单幽灵]",
        lambda root: _edit_json(
            root / "assets/plugins/manifest.json",
            lambda doc: doc["entries"].append(
                {
                    "id": "ondra-ghost",
                    "name": "幽灵",
                    "version": "0.1.0",
                    "kind": "core",
                    "group": "core",
                    "layer": "核心插件",
                    "builtIn": True,
                    "enabled": True,
                    "glyph": "",
                    "desc": "幽灵条目。",
                }
            ),
        ),
    )
    return probes


def main() -> int:
    try:
        probes = negative_self_test()
    except AssertionError as error:
        print(f"FAIL 布局门禁自测失败：{error}")
        return 1

    problems, stats = analyze(ROOT)
    print(
        f"插件目录 {stats['plugins']} 个："
        f"ondra-core {stats['core']} / ondra-extensions {stats['extensions']} / ondra-custom {stats['custom']}；"
        f"implementation {stats['impl']} / declaration {stats['decl']}；"
        f"src {stats['src']}；manifest {stats['manifest']} 条"
    )
    if problems:
        print(f"\n发现 {len(problems)} 处不一致：")
        for line in problems:
            print(f"  {line}")
        return 1
    print(
        f"OK 布局门禁通过（{stats['plugins']} 个插件、四类目录与 README、plugin.json 字段/kind/layer/closable、"
        f"LAYOUT 目录/计数/设置分类、manifest 同步均一致；含 {probes} 项正反自测）"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
