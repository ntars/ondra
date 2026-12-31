#ifndef ONDRA_SHARED_WINDOW_GEOMETRY_H_
#define ONDRA_SHARED_WINDOW_GEOMETRY_H_

// 桌面窗口几何的原生常量与纯计算（Windows / Linux 原生入口共用）。
//
// 与 `lib/app/version.dart` 的 `ondraWindowWidth/Height/Min*` 保持同值，
// 由 `tool/check_window_geometry.mjs` 门禁核对。macOS 由 AppKit 的
// `frameRect(forContentRect:)` 处理无标题栏内容区；Windows 与 Linux 保留
// 系统标题栏，但内容区同样固定为 960×600、最小尺寸同值、启动居中。
namespace ondra {

constexpr int kWindowWidth = 960;
constexpr int kWindowHeight = 600;
constexpr int kMinWindowWidth = 960;
constexpr int kMinWindowHeight = 600;

struct WindowSize {
  int width;
  int height;
};

struct WindowPoint {
  int x;
  int y;
};

// 逻辑像素（96 DPI）→ 物理像素。四舍五入，避免 125% 缩放向下取整少 1px。
inline int ScaleForDpi(int logical, unsigned int dpi) {
  const int effective = dpi == 0 ? 96 : static_cast<int>(dpi);
  return (logical * effective + 48) / 96;
}

inline WindowPoint CenterInWorkArea(WindowSize window, WindowPoint work_origin,
                                    WindowSize work_area) {
  int x = work_origin.x + (work_area.width - window.width) / 2;
  int y = work_origin.y + (work_area.height - window.height) / 2;
  // 窗口比工作区大时贴左上角，不把窗口推到屏幕外（负坐标）。
  if (x < work_origin.x) x = work_origin.x;
  if (y < work_origin.y) y = work_origin.y;
  return WindowPoint{x, y};
}

}  // namespace ondra

#endif  // ONDRA_SHARED_WINDOW_GEOMETRY_H_
