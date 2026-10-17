#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter_windows.h>
#include <io.h>
#include <windows.h>

#include <iostream>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

#include "flutter_window.h"
#include "utils.h"

namespace {

bool HasArg(const std::vector<std::string>& args, const char* arg) {
  for (const auto& a : args) {
    if (a == arg) return true;
  }
  return false;
}

const char* ArgValue(const std::vector<std::string>& args, const char* prefix) {
  const size_t n = strlen(prefix);
  for (const auto& a : args) {
    if (a.compare(0, n, prefix) == 0) return a.c_str() + n;
  }
  return nullptr;
}

// An environment variable's value ("" when unset).
std::wstring EnvVar(const wchar_t* name) {
  wchar_t buf[1024];
  const DWORD n = ::GetEnvironmentVariableW(name, buf, 1024);
  return n > 0 && n < 1024 ? std::wstring(buf, n) : std::wstring();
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

  // MCSM_LOG_FILE=<file>: the app's stdout and stderr (Dart's print) go to
  // that file. A GUI program started from a scheduled task or an SSH session
  // has no console to write to.
  if (const std::wstring log = EnvVar(L"MCSM_LOG_FILE"); !log.empty()) {
    FILE* unused;
    if (_wfreopen_s(&unused, log.c_str(), L"w", stdout) == 0) {
      _dup2(_fileno(stdout), 2);
      setvbuf(stdout, nullptr, _IONBF, 0);
      // The engine's own C runtime (flutter_windows.dll) re-opens its
      // streams from the process's standard handles.
      const HANDLE file = reinterpret_cast<HANDLE>(_get_osfhandle(_fileno(stdout)));
      ::SetStdHandle(STD_OUTPUT_HANDLE, file);
      ::SetStdHandle(STD_ERROR_HANDLE, file);
      std::ios::sync_with_stdio();
      FlutterDesktopResyncOutputStreams();
    }
  }

  flutter::DartProject project(L"data");
  project.set_enable_flutter_gpu(true);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // Unattended runs (macos/Runner/MainFlutterWindow.swift does the same):
  // captures (--capture=), --background=on, or MCSM_BACKGROUND=1 from the
  // scripts unless --background=off. The window never activates or takes
  // focus (so the game's pointer warps never fire) and sits small in the
  // work area's bottom-right corner; --window=WxH sets its size (default
  // 480x270).
  const bool env_background = EnvVar(L"MCSM_BACKGROUND") == L"1";
  const bool background =
      ArgValue(command_line_arguments, "--capture=") != nullptr ||
      HasArg(command_line_arguments, "--background=on") ||
      (env_background && !HasArg(command_line_arguments, "--background=off"));
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (background) {
    unsigned w = 480, h = 270;
    if (const char* s = ArgValue(command_line_arguments, "--window=")) {
      unsigned sw = 0, sh = 0;
      if (sscanf_s(s, "%ux%u", &sw, &sh) == 2 && sw > 0 && sh > 0) {
        w = sw;
        h = sh;
      }
    }
    RECT work{};
    SystemParametersInfo(SPI_GETWORKAREA, 0, &work, 0);
    size = Win32Window::Size(w, h);
    // Create scales the origin by the monitor's DPI too.
    HMONITOR monitor = MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY);
    const double scale = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
    const double right = work.right / scale, bottom = work.bottom / scale;
    origin = Win32Window::Point(
        static_cast<unsigned>(right > w + 12 ? right - w - 12 : 0),
        static_cast<unsigned>(bottom > h + 12 ? bottom - h - 12 : 0));
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  window.SetBackground(background);
  if (!window.Create(L"mcsm", origin, size)) {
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
