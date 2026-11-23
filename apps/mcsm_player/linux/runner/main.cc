#include <dlfcn.h>

#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>

#include "my_application.h"

namespace {

// The Dart VM's new-generation size (MB) on the mcsm6 engine; see
// macos/Runner/MainFlutterWindow.swift (mcsmApplyDartFlags), which this
// mirrors: --new-gen=<MB> (0: the VM's default) overrides it, MCSM_DART_FLAGS
// adds flags, and FLUTTER_ENGINE_SWITCHES already set wins.
constexpr int kDefaultNewGenMB = 64;

void ApplyDartFlags(int argc, char** argv) {
  if (getenv("FLUTTER_ENGINE_SWITCHES") != nullptr) return;
  auto features = reinterpret_cast<int64_t (*)()>(
      dlsym(RTLD_DEFAULT, "InternalFlutterGpu_PrismarineFeatures"));
  if (features == nullptr || (features() & 4) == 0) return;
  int mb = kDefaultNewGenMB;
  for (int i = 1; i < argc; i++) {
    if (strncmp(argv[i], "--new-gen=", 10) == 0) mb = atoi(argv[i] + 10);
  }
  std::string flags;
  if (mb > 0) flags = "--new_gen_semi_max_size=" + std::to_string(mb);
  if (const char* extra = getenv("MCSM_DART_FLAGS"); extra && *extra) {
    if (!flags.empty()) flags += ",";
    flags += extra;
  }
  if (flags.empty()) return;
  setenv("FLUTTER_ENGINE_SWITCHES", "1", 1);
  setenv("FLUTTER_ENGINE_SWITCH_1", ("dart-flags=" + flags).c_str(), 1);
}

}  // namespace

int main(int argc, char** argv) {
  ApplyDartFlags(argc, argv);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
