#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter_windows.h>
#include <windows.h>

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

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

// The Dart VM's new-generation size (MB) on the mcsm6 engine; see
// macos/Runner/MainFlutterWindow.swift (mcsmApplyDartFlags), which this
// mirrors: --new-gen=<MB> (0: the VM's default) overrides it, MCSM_DART_FLAGS
// adds flags, and FLUTTER_ENGINE_SWITCHES already set wins. Set in the
// process environment (SetEnvironmentVariable), which the mcsm6 engine reads
// live (patch 0007): flutter_windows.dll links the C runtime statically, and
// that runtime's getenv works on a copy taken when the DLL loaded.
constexpr int kDefaultNewGenMB = 64;

void ApplyDartFlags(const std::vector<std::string>& args) {
  if (!EnvVar(L"FLUTTER_ENGINE_SWITCHES").empty()) return;
  HMODULE engine = ::GetModuleHandleW(L"flutter_windows.dll");
  auto features = engine == nullptr
                      ? nullptr
                      : reinterpret_cast<int64_t (*)()>(::GetProcAddress(
                            engine, "InternalFlutterGpu_PrismarineFeatures"));
  if (features == nullptr || (features() & 4) == 0) return;
  int mb = kDefaultNewGenMB;
  if (const char* v = ArgValue(args, "--new-gen=")) mb = atoi(v);
  std::wstring flags;
  if (mb > 0) flags = L"--new_gen_semi_max_size=" + std::to_wstring(mb);
  const std::wstring extra = EnvVar(L"MCSM_DART_FLAGS");
  if (!extra.empty()) {
    if (!flags.empty()) flags += L",";
    flags += extra;
  }
  if (flags.empty()) return;
  ::SetEnvironmentVariableW(L"FLUTTER_ENGINE_SWITCHES", L"1");
  ::SetEnvironmentVariableW(L"FLUTTER_ENGINE_SWITCH_1",
                            (L"dart-flags=" + flags).c_str());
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
  project.set_enable_flutter_gpu(true);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // Unattended runs (macos/Runner/MainFlutterWindow.swift does the same):
  // captures (--capture=), --background=on, or MCSM_BACKGROUND=1 from the
  // scripts unless --background=off. The window never activates or takes
  // focus (so the game's pointer warps never fire) and sits small in the
  // work area's bottom-right corner; --window=WxH sets its size (default
  // 480x270; with --shot-at 1920x1080, the screenshot's full size).
  const bool env_background = EnvVar(L"MCSM_BACKGROUND") == L"1";
  const bool background =
      ArgValue(command_line_arguments, "--capture=") != nullptr ||
      HasArg(command_line_arguments, "--background=on") ||
      (env_background && !HasArg(command_line_arguments, "--background=off"));
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (background) {
    const bool shot = ArgValue(command_line_arguments, "--shot-at=") != nullptr;
    unsigned w = shot ? 1920 : 480, h = shot ? 1080 : 270;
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

  ApplyDartFlags(command_line_arguments);
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  window.SetBackground(background);
  if (!window.Create(L"Lectern", origin, size)) {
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
