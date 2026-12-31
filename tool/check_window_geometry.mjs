#!/usr/bin/env node
/**
 * 桌面窗口几何门禁（路线图：Windows / Linux 原生窗口尺寸）。
 *
 * 目标口径来自 `lib/app/version.dart` 与文档：桌面窗口内容区 960×600、
 * 最小尺寸同值、每次启动居中、不记忆上次尺寸。macOS 已由
 * `MainFlutterWindow.swift` 用 `frameRect(forContentRect:)` 完成；本门禁守住
 * Windows（`win32_window.cpp` / `flutter_window.cpp`）与 Linux
 * (`my_application.cc`) 的原生实现，并核对三端常量与 `shared/window_geometry.h`。
 *
 * 结构：
 * 1. 静态核对三端入口的常量与 API 接线，带负向探针；
 * 2. 运行 `test/window_geometry_test.mjs`，用宿主编译器真实编译执行纯函数
 *    （DPI 缩放、工作区居中、越界钳制）。
 *
 * 无法在 CI/macOS 上替代的真机项：Windows 实际非客户区像素与 DPI 切换重排、
 * Linux GTK/Wayland 实际窗口位置与最小尺寸约束，见报告清单。
 *
 * 用法：node tool/check_window_geometry.mjs
 */
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';

const TOOL_DIR = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(TOOL_DIR, '..');

let ok = 0;
const fails = [];
function check(label, condition, detail) {
  if (condition) {
    ok += 1;
    return;
  }
  fails.push(detail === undefined ? label : `${label} —— ${detail}`);
}

function read(rel) {
  return readFileSync(join(ROOT, rel), 'utf8');
}

const FILES = {
  versionDart: 'lib/app/version.dart',
  shared: 'shared/window_geometry.h',
  macos: 'macos/Runner/MainFlutterWindow.swift',
  windowsMain: 'windows/runner/main.cpp',
  windowsHeader: 'windows/runner/win32_window.h',
  windowsCpp: 'windows/runner/win32_window.cpp',
  flutterWindow: 'windows/runner/flutter_window.cpp',
  linux: 'linux/runner/my_application.cc',
  readme: 'README.md',
  readmeEn: 'README.en.md',
  designNotes: 'docs/design-notes.md',
  platforms: 'docs/platforms.md',
};

const sources = Object.fromEntries(
  Object.entries(FILES).map(([key, rel]) => [key, read(rel)]),
);

function valueOf(text, re, label) {
  const m = re.exec(text);
  if (!m) return { error: `找不到 ${label}` };
  return { value: m[1] };
}

function validate(src) {
  const problems = [];
  const need = (label, condition, detail) => {
    if (!condition) problems.push(detail ? `${label}：${detail}` : label);
  };

  // ── 1) 常量单一真源：version.dart ↔ shared/window_geometry.h ─────────
  const dart = {
    width: valueOf(src.versionDart, /ondraWindowWidth\s*=\s*([0-9.]+)\s*;/, 'ondraWindowWidth'),
    height: valueOf(src.versionDart, /ondraWindowHeight\s*=\s*([0-9.]+)\s*;/, 'ondraWindowHeight'),
    minWidth: valueOf(src.versionDart, /ondraWindowMinWidth\s*=\s*([0-9.]+)\s*;/, 'ondraWindowMinWidth'),
    minHeight: valueOf(src.versionDart, /ondraWindowMinHeight\s*=\s*([0-9.]+)\s*;/, 'ondraWindowMinHeight'),
  };
  for (const [key, item] of Object.entries(dart)) {
    if (item.error) problems.push(`lib/app/version.dart ${item.error}`);
  }
  const header = {
    width: valueOf(src.shared, /kWindowWidth\s*=\s*(\d+)\s*;/, 'kWindowWidth'),
    height: valueOf(src.shared, /kWindowHeight\s*=\s*(\d+)\s*;/, 'kWindowHeight'),
    minWidth: valueOf(src.shared, /kMinWindowWidth\s*=\s*(\d+)\s*;/, 'kMinWindowWidth'),
    minHeight: valueOf(src.shared, /kMinWindowHeight\s*=\s*(\d+)\s*;/, 'kMinWindowHeight'),
  };
  for (const [key, item] of Object.entries(header)) {
    if (item.error) problems.push(`shared/window_geometry.h ${item.error}`);
  }
  for (const key of ['width', 'height', 'minWidth', 'minHeight']) {
    const a = dart[key].value;
    const b = header[key].value;
    if (a && b && Number(a) !== Number(b)) {
      problems.push(`窗口常量不一致：version.dart ${a} vs window_geometry.h ${b}（${key}）`);
    }
  }
  need(
    'shared/window_geometry.h 提供 DPI 缩放与居中纯函数',
    src.shared.includes('ScaleForDpi') && src.shared.includes('CenterInWorkArea'),
  );

  // ── 2) macOS：无标题栏、内容 960×600、最小同值、居中 ────────────────
  need(
    'macOS 主窗按内容区 960×600 且用 frameRect 换算外框',
    src.macos.includes('contentSize = NSSize(width: 960, height: 600)') &&
      /frameRect\(\s*forContentRect:/.test(src.macos),
  );
  need(
    'macOS 最小尺寸等于内容尺寸并从工作区居中',
    src.macos.includes('contentMinSize = contentSize') &&
      src.macos.includes('visible.midX - frameSize.width / 2') &&
      src.macos.includes('visible.midY - frameSize.height / 2'),
  );

  // ── 3) Windows：客户区 960×600、非客户区换算、DPI、居中、最小外框 ──
  need(
    'Windows main 用共享常量按客户区建窗（不再写死 1280×720 或 (10,10)）',
    src.windowsMain.includes('ondra::kWindowWidth') &&
      src.windowsMain.includes('ondra::kWindowHeight') &&
      src.windowsMain.includes('window.Create(') &&
      !/1280\s*,\s*720/.test(src.windowsMain) &&
      !/Point\s+origin\s*\(/.test(src.windowsMain),
  );
  need(
    'Windows Win32Window 声明客户区建窗与外框换算',
    /Create\s*\(\s*const std::wstring& title,\s*const Size& client_size\s*\)/.test(
      src.windowsHeader,
    ) && /WindowSizeForClient\s*\(\s*const Size& client,\s*UINT dpi\s*\)/.test(src.windowsHeader),
  );
  need(
    'Windows 外框换算覆盖 DPI 并按客户区加非客户区',
    src.windowsCpp.includes('../../shared/window_geometry.h') &&
      src.windowsCpp.includes('ScaleForDpi') &&
      src.windowsCpp.includes('AdjustWindowRectExForDpi') &&
      src.windowsCpp.includes('AdjustWindowRectEx(') &&
      src.windowsCpp.includes('WindowSizeForClient') &&
      src.windowsCpp.includes('WS_OVERLAPPEDWINDOW') &&
      !/int Scale\(/.test(src.windowsCpp),
  );
  need(
    'Windows 首次显示前在主显示器工作区居中',
    src.windowsCpp.includes('MONITOR_DEFAULTTOPRIMARY') &&
      src.windowsCpp.includes('GetMonitorInfo(monitor, &monitor_info)') &&
      src.windowsCpp.includes('CenterInWorkArea') &&
      /CreateWindow\([\s\S]*origin\.x,\s*origin\.y/.test(src.windowsCpp),
  );
  need(
    'Windows 最小尺寸用 WindowSizeForClient 换算成外框后再钳',
    src.flutterWindow.includes('../../shared/window_geometry.h') &&
      src.flutterWindow.includes('WM_GETMINMAXINFO') &&
      src.flutterWindow.includes('Win32Window::WindowSizeForClient') &&
      src.flutterWindow.includes('ondra::kMinWindowWidth') &&
      src.flutterWindow.includes('ondra::kMinWindowHeight') &&
      !/kMinWindowWidth\s*\*\s*scale/.test(src.flutterWindow),
  );

  // ── 4) Linux：GTK 默认 960×600、最小几何提示、启动居中、标题 ────────
  need(
    'Linux GTK 默认内容区 960×600 且最小尺寸同值',
    src.linux.includes('../../shared/window_geometry.h') &&
      src.linux.includes(
        'gtk_window_set_default_size(window, ondra::kWindowWidth, ondra::kWindowHeight)',
      ) &&
      src.linux.includes('geometry.min_width = ondra::kMinWindowWidth') &&
      src.linux.includes('geometry.min_height = ondra::kMinWindowHeight') &&
      src.linux.includes('gtk_window_set_geometry_hints') &&
      src.linux.includes('GDK_HINT_MIN_SIZE') &&
      !/1280\s*,\s*720/.test(src.linux),
  );
  need(
    'Linux 启动时在工作区居中且标题不是模板名 ondra',
    src.linux.includes('gdk_monitor_get_workarea') &&
      src.linux.includes('CenterInWorkArea') &&
      src.linux.includes('gtk_window_move(window, origin.x, origin.y)') &&
      /gtk_window_set_title\(window,\s*"/.test(src.linux) &&
      !/gtk_window_set_title\(window,\s*"ondra"/.test(src.linux),
  );

  // ── 5) 文档状态与原生实现一致 ───────────────────────────────────────
  const readmeRoadmap = (src.readme.match(/^.*Windows \/ Linux 原生窗口尺寸下沉.*$/m) ?? [''])[0];
  need(
    'README 路线图标记 Windows / Linux 原生窗口尺寸已完成（不再写计划中）',
    /已完成|已交付/.test(readmeRoadmap) && !/计划中/.test(readmeRoadmap),
    readmeRoadmap || '缺少路线图行',
  );
  const readmeEnRoadmap = (src.readmeEn.match(/^.*Native window sizing on Windows \/ Linux.*$/m) ?? [''])[0];
  need(
    'README.en 路线图标记 Native window sizing 已完成',
    /Implemented|Delivered/i.test(readmeEnRoadmap) && !/Planned/i.test(readmeEnRoadmap),
    readmeEnRoadmap || '缺少路线图行',
  );
  need(
    'design-notes 不再写 Windows/Linux 窗口尺寸尚未下沉',
    !src.designNotes.includes('窗口尺寸尚未下沉到原生入口') &&
      src.designNotes.includes('shared/window_geometry.h'),
  );
  need(
    'platforms 说明原生窗口入口与内容区 960×600',
    src.platforms.includes('960×600') && src.platforms.includes('window_geometry'),
  );

  return problems;
}

check('窗口几何相关源文件都存在', Object.values(FILES).every((rel) => {
  try {
    read(rel);
    return true;
  } catch (_) {
    return false;
  }
}));

const problems = validate(sources);
check(
  'macOS / Windows / Linux 原生窗口几何与文档口径一致',
  problems.length === 0,
  problems.join('；'),
);

// ── 负向探针：关键接线被拆掉时，校验必须判红 ──────────────────────────
const badWindowsCenter = {
  ...sources,
  windowsCpp: sources.windowsCpp.replaceAll('CenterInWorkArea', 'CenterWindow'),
};
check(
  '反证：Windows 去掉工作区居中会判红',
  validate(badWindowsCenter).some((line) => line.includes('居中')),
);
const badWindowsMin = {
  ...sources,
  flutterWindow: sources.flutterWindow.replaceAll('WindowSizeForClient', 'RawSize'),
};
check(
  '反证：Windows 最小尺寸不再换算外框会判红',
  validate(badWindowsMin).some((line) => line.includes('WindowSizeForClient')),
);
const badLinuxSize = {
  ...sources,
  linux: sources.linux.replace(
    'gtk_window_set_default_size(window, ondra::kWindowWidth, ondra::kWindowHeight)',
    'gtk_window_set_default_size(window, 1280, 720)',
  ),
};
check(
  '反证：Linux 退回模板 1280×720 会判红',
  validate(badLinuxSize).some((line) => line.includes('Linux GTK 默认内容区')),
);
const badConstant = {
  ...sources,
  shared: sources.shared.replace('kWindowWidth = 960;', 'kWindowWidth = 800;'),
};
check(
  '反证：共享常量与 version.dart 不一致会判红',
  validate(badConstant).some((line) => line.includes('窗口常量不一致')),
);
const badDocs = {
  ...sources,
  designNotes: `${sources.designNotes}\n窗口尺寸尚未下沉到原生入口`,
};
check(
  '反证：design-notes 退回旧说法会判红',
  validate(badDocs).some((line) => line.includes('design-notes')),
);

// ── 纯函数单测：用宿主编译器真实编译 shared/window_geometry.h ─────────
const testRun = spawnSync(
  process.execPath,
  ['--test', join(ROOT, 'test', 'window_geometry_test.mjs')],
  { cwd: ROOT, encoding: 'utf8', timeout: 60_000 },
);
const testOut = `${testRun.stdout ?? ''}${testRun.stderr ?? ''}`;
check(
  '窗口几何纯函数单测（含 DPI 缩放 / 居中 / 越界钳制）通过',
  testRun.status === 0,
  testOut.trim().split('\n').slice(-3).join(' '),
);

if (fails.length > 0) {
  console.error(`FAIL 窗口几何门禁（${fails.length} 项失败 / ${ok} 项通过）`);
  for (const line of fails) console.error(`  · ${line}`);
  process.exit(1);
}
console.log(
  `OK 窗口几何门禁通过（${ok} 项断言：三端常量一致、Windows 客户区换算/DPI/居中/最小外框、` +
    'Linux GTK 默认尺寸/最小提示/居中、macOS 无标题栏内容区、文档状态与纯函数单测）',
);
