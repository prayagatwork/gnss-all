#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>

#include "flutter_window.h"
#include "utils.h"

namespace {

Win32Window::Point GetCenteredOriginForSize(const Win32Window::Size& size) {
  RECT work_area;
  if (!::SystemParametersInfo(SPI_GETWORKAREA, 0, &work_area, 0)) {
    return Win32Window::Point(10, 10);
  }

  const int work_width = work_area.right - work_area.left;
  const int work_height = work_area.bottom - work_area.top;
  const int x = work_area.left + ((work_width - static_cast<int>(size.width)) / 2);
  const int y =
      work_area.top + ((work_height - static_cast<int>(size.height)) / 2);
  return Win32Window::Point(static_cast<unsigned int>(std::max(x, 0)),
                            static_cast<unsigned int>(std::max(y, 0)));
}

Win32Window::Size GetDefaultWindowSize() {
  RECT work_area;
  if (!::SystemParametersInfo(SPI_GETWORKAREA, 0, &work_area, 0)) {
    return Win32Window::Size(960, 600);
  }

  const int work_width = work_area.right - work_area.left;
  const int work_height = work_area.bottom - work_area.top;
  const int width = std::max(work_width / 2, 640);
  const int height = std::max(work_height / 2, 400);
  return Win32Window::Size(static_cast<unsigned int>(width),
                           static_cast<unsigned int>(height));
}

}  // namespace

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
  Win32Window::Size size = GetDefaultWindowSize();
  Win32Window::Point origin = GetCenteredOriginForSize(size);
  if (!window.Create(L"GNSS TrackMap", origin, size)) {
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
