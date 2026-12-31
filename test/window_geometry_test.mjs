/**
 * 桌面窗口几何纯函数的单测。
 *
 * Windows / Linux 的原生 runner 无法在 macOS 或 ubuntu 上直接启动，但窗口尺寸
 * 换算与居中算法被抽到 `shared/window_geometry.h`，可以用宿主编译器真实编译
 * 执行。这里验证三件事：
 * 1. 逻辑像素按 96 DPI 基准换算到 100% / 125% / 150% / 200%；
 * 2. 含标题栏/边框的工作区居中（含多显示器偏移与任务栏）；
 * 3. 窗口大于工作区时贴左上角，不产生负坐标。
 *
 * 真机仍需验证：Windows 实际非客户区像素、DPI 切换重排、窗口显示时机；
 * Linux GTK/Wayland 实际窗口位置与最小尺寸约束（见工具门禁的静态部分）。
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = fileURLToPath(new URL('..', import.meta.url));

function findCompiler() {
  if (process.env.CXX) return process.env.CXX;
  for (const candidate of ['c++', 'clang++', 'g++', 'cl']) {
    const probe = spawnSync(candidate, ['--version'], { encoding: 'utf8' });
    if (probe.status === 0) return candidate;
  }
  return null;
}

const compiler = findCompiler();

test(
  'C++ 窗口几何纯函数：DPI 缩放、居中与越界钳制',
  { skip: compiler === null ? '本机没有可用的 C++ 编译器' : false },
  () => {
    const tmp = mkdtempSync(join(tmpdir(), 'ondra-window-geometry-'));
    try {
      const harness = join(tmp, 'harness.cpp');
      const binary = join(tmp, process.platform === 'win32' ? 'harness.exe' : 'harness');
      writeFileSync(
        harness,
        `#include <cstdio>
#include "shared/window_geometry.h"

static int Expect(int actual, int expected, const char* label) {
  if (actual == expected) return 0;
  std::fprintf(stderr, "%s: expected %d, got %d\\n", label, expected, actual);
  return 1;
}

int main() {
  int failed = 0;
  failed += Expect(ondra::kWindowWidth, 960, "kWindowWidth");
  failed += Expect(ondra::kWindowHeight, 600, "kWindowHeight");
  failed += Expect(ondra::kMinWindowWidth, 960, "kMinWindowWidth");
  failed += Expect(ondra::kMinWindowHeight, 600, "kMinWindowHeight");

  failed += Expect(ondra::ScaleForDpi(960, 96), 960, "960 @ 96dpi");
  failed += Expect(ondra::ScaleForDpi(960, 120), 1200, "960 @ 120dpi");
  failed += Expect(ondra::ScaleForDpi(600, 120), 750, "600 @ 120dpi");
  failed += Expect(ondra::ScaleForDpi(600, 144), 900, "600 @ 144dpi");
  failed += Expect(ondra::ScaleForDpi(960, 192), 1920, "960 @ 192dpi");
  failed += Expect(ondra::ScaleForDpi(600, 0), 600, "dpi=0 回落 96");

  const ondra::WindowPoint centered = ondra::CenterInWorkArea(
      ondra::WindowSize{976, 639}, ondra::WindowPoint{0, 0},
      ondra::WindowSize{1920, 1040});
  failed += Expect(centered.x, 472, "centered.x");
  failed += Expect(centered.y, 200, "centered.y");

  const ondra::WindowPoint offset = ondra::CenterInWorkArea(
      ondra::WindowSize{976, 639}, ondra::WindowPoint{1920, 40},
      ondra::WindowSize{1920, 1040});
  failed += Expect(offset.x, 2392, "offset.x");
  failed += Expect(offset.y, 240, "offset.y");

  const ondra::WindowPoint clamped = ondra::CenterInWorkArea(
      ondra::WindowSize{1200, 900}, ondra::WindowPoint{100, 50},
      ondra::WindowSize{1000, 700});
  failed += Expect(clamped.x, 100, "clamped.x");
  failed += Expect(clamped.y, 50, "clamped.y");

  if (failed != 0) return 1;
  std::printf("OK window_geometry 16 assertions\\n");
  return 0;
}
`,
      );
      const compile = spawnSync(
        compiler,
        ['-std=c++14', '-Wall', '-Wextra', '-Werror', '-I', ROOT, harness, '-o', binary],
        { encoding: 'utf8' },
      );
      assert.equal(compile.status, 0, `编译失败：\n${compile.stdout}\n${compile.stderr}`);
      const run = spawnSync(binary, [], { encoding: 'utf8' });
      assert.equal(run.status, 0, `运行失败：\n${run.stdout}\n${run.stderr}`);
      assert.match(run.stdout, /OK window_geometry 16 assertions/);
      assert.ok(existsSync(binary));
    } finally {
      rmSync(tmp, { recursive: true, force: true });
    }
  },
);
