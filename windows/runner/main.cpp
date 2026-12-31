#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "../../shared/window_geometry.h"
#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  // 与 macOS 同一个内容区基线：960×600（`shared/window_geometry.h` 与
  // `lib/app/version.dart` 同值）。模板默认是外层 1280×720、固定在 (10,10)；
  // 这里按内容区算外框并在工作区居中，避免标题栏把内容吃掉一截。
  Win32Window::Size size(static_cast<unsigned int>(ondra::kWindowWidth),
                         static_cast<unsigned int>(ondra::kWindowHeight));
  // 标题用产品名，不是包名。模板的 `L"ondra"` 是工程名，出现在任务栏和
  // Alt+Tab 里；macOS 那边窗口标题是「空谷」。
  if (!window.Create(L"空谷 Ondra", size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
