#include <dlfcn.h>
#include <malloc.h>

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

// glibc gives each thread that meets a busy arena an arena of its own, up to
// eight a core, and an arena keeps the pages that its allocations freed. The
// player's threads left 270 to 715 MB free in 81 arenas. MALLOC_ARENA_MAX or
// GLIBC_TUNABLES set the limit instead.
constexpr int kArenaMax = 4;

void LimitArenas() {
#ifdef M_ARENA_MAX
  if (getenv("MALLOC_ARENA_MAX") != nullptr) return;
  if (const char* t = getenv("GLIBC_TUNABLES");
      t != nullptr && strstr(t, "arena_max") != nullptr) {
    return;
  }
  mallopt(M_ARENA_MAX, kArenaMax);
#endif
}

}  // namespace

int main(int argc, char** argv) {
  LimitArenas();
  ApplyDartFlags(argc, argv);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
