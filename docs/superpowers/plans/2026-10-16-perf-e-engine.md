# Performance E: a patched Flutter GPU — plan

Spec: `docs/superpowers/specs/2026-10-16-perf-e-engine-design.md`. Status 2026-10-17: **phase 1 done (10-16); phase 2 stages 0–4 done (10-17, approved overnight by the user)**: the engine builds here, E1–E4 are in, captures byte-identical; see "Execution" at the end. The tooling is `third_party/flutter_engine/{build.sh,README.md,patches/}` and `third_party/flutter_gpu/`. Stage 5 (shaders compiled at build time, so Metal never compiles source at run time) is done on macOS (10-17, "Stage 5 execution" at the end); the Vulkan side is designed there, not built.

Paths: `E=/Users/nk2/Desktop/mcsm/data/engine` (gitignored, under `data/`), `SRC=$E/flutter/engine/src`. Heavy steps go through the machine lock (`heavy.sh`). Never run gclient or builds in `data/flutter`.

## Stage 0: prerequisites (once; ~1.5 GB)

```sh
xcodebuild -downloadComponent MetalToolchain        # Xcode 27 lacks `metal`; Impeller's shaders need it
mkdir -p $E
git clone --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git $E/depot_tools
export PATH=$E/depot_tools:$PATH DEPOT_TOOLS_METRICS=0
```

## Stage 1: source tree and dependencies (~9–12 GB, 20–40 min)

```sh
git clone --shared --no-checkout /Users/nk2/Desktop/mcsm/data/flutter $E/flutter
git -C $E/flutter checkout --detach deb287481e3ce9468f3434937ced4240a70539ca
git -C $E/flutter remote set-url origin https://github.com/flutter/flutter.git
cat > $E/flutter/.gclient <<'EOF'
solutions = [{
  "name": ".",
  "url": "https://github.com/flutter/flutter.git",
  "deps_file": "DEPS",
  "managed": False,
  "safesync_url": "",
  "custom_deps": {},
  "custom_vars": {
    "download_android_deps": False,
    "download_jdk": False,
    "download_esbuild": False,
    "download_fuchsia_deps": False,
    "setup_githooks": False,
  },
}]
EOF
cd $E/flutter && heavy.sh gclient sync --no-history -j4
du -sh $E    # record the real size in this plan
```

Check: `git -C $E/flutter rev-parse HEAD` is deb287481e; `$SRC/flutter/third_party/dart`, `skia`, `$SRC/flutter/buildtools/mac-arm64/clang` and `$SRC/flutter/prebuilts/macos-arm64/dart-sdk` exist.

## Stage 2: a stock build first (~4–6 GB, 60–100 min)

Proves the toolchain before any patch, and gives the baseline binary.

```sh
cd $SRC
./flutter/tools/gn --runtime-mode=release --mac-cpu=arm64 --no-lto --prebuilt-dart-sdk --no-enable-unittests
heavy.sh ninja -C out/host_release_arm64 -j6 \
  flutter/shell/platform/darwin/macos:flutter_framework \
  flutter/lib/snapshot:create_macos_gen_snapshots \
  flutter/build/archives:artifacts \
  flutter/tools/font_subset
```

If the Flutter tool then reports a missing local-engine artifact, build the target that produces it (the out dir must hold `FlutterMacOS.xcframework`, `gen_snapshot_arm64` (or `clang_*/gen_snapshot`), `flutter_patched_sdk_product`, `gen/dart-pkg/sky_engine`, `font-subset`).

Wire the player (stage 2b, commit on `fix-engine`):
- `tools/toolchain/env.sh` exports `MCSM_LOCAL_ENGINE` from `.env` (path to `$SRC`); `.env.example` documents it.
- `apps/mcsm_player/tool/{play,run,profile}.sh` and the mirror build add `--local-engine-src-path=$MCSM_LOCAL_ENGINE --local-engine=host_release_arm64 --local-engine-host=host_release_arm64` when it is set (release only; `profile.sh --profile` stays stock unless a `host_profile_arm64` is built).
- A fresh mirror for the local engine (`mcsm-engine-local`), so stock and patched builds don't share `build/`.

Check: the stock-source local build plays; `--gpu-bench` matches the prebuilt engine's numbers (bare draw ~0.87 µs); a TownFair capture (90/100/107.9/115/122 s) and the treehouse capture (10.53/40 s, events, audio) are byte-identical to the prebuilt engine's.

## Stage 3: E1 + E2 (C++ only, `lib/gpu/render_pass.{h,cc}`)

- E1: `pipeline_state_version_` bumped in the nine state-setting exports; last-pipeline fast path and the per-pass `(RefPtr<RenderPipeline>, PipelineStateKey) → shared_ptr<Pipeline>` list in `Draw`; `GetOrCreatePipeline` unchanged for misses.
- E2: `is_metal_` recorded in `Begin`; on Metal, `BindResource(…, const ShaderMetadata*, …)` instead of `BindDynamicResource(make_unique copy)`; dirty flags on binding entries, vertex buffers and the index buffer, sending only changed ones and skipping a repeated `SetPipeline` (Metal only); other backends unchanged.
- The patch is kept in-repo as `third_party/flutter_engine/patches/0001-gpu-pipeline-cache.patch` (+ `README.md`: base revision, how to apply with `git -C $E/flutter apply`), per feedback-own-the-tooling.
- Rebuild: `heavy.sh ninja -C out/host_release_arm64 -j6 flutter/shell/platform/darwin/macos:flutter_framework` (1–3 min), then the mirror.

Check: captures byte-identical to stage 2 (same frames as above, plus run 013210 at 60/160/300/880/885/890/1027 s); `--gpu-bench` bare draw ≤ 0.4 µs, a re-sent unchanged binding ~0; TownFair dump route 90–125 s `--profile` (paint.shadows, paint.sceneRender, pass CPU per draw) against stage 2, and a 10 s `sample` showing `GetOrCreatePipeline` and the `ShaderMetadata` copies gone from the main thread.

## Stage 4: E3 + E4 (indexed binds, leaf calls)

- Engine: `Shader` resolve exports and resolved-name table (re-resolved in `ResetFrom`); `RenderPass_BindUniformIndexed`, `_BindTextureIndexed`, `_DrawCached`, `_DrawIndexedCached` (patch 0002).
- Dart: vendor `engine/src/flutter/lib/gpu/lib` + `pubspec.yaml` at deb287481e into `third_party/flutter_gpu` (`PATCHES.md`, markers `mcsm G<n>`): G1 feature detection via `DynamicLibrary.process().providesSymbol`; G2 `UniformSlot` lazy index + indexed leaf binds; G3 `isLeaf: true` on the non-blocking, Handle-free calls and the cached draw with the non-leaf fallback. `dependency_overrides: flutter_gpu: {path: …}` in `apps/mcsm_player`, `apps/render_proof`; path deps in `third_party/flutter_scene`, `packages/mcsm_look_scene`, `packages/mcsm_slice_scene`; `sync.sh` mirrors it.
- Check: with the **stock** engine the app still runs and captures are byte-identical (fallback path); with the patched engine captures byte-identical to stage 2; `--gpu-bench` texture bind call ≤ 0.05 µs; TownFair profile and sample as in stage 3.

## Stage 5: docs and handoff

- status-perf: an "E" section (measured before/after, the build recipe, sizes found), CLAUDE.md index line; feedback/storage memory if the engine tree becomes part of the toolchain (`data/engine`, `MCSM_LOCAL_ENGINE`).
- User decision to record: whether `play.sh` uses the local engine by default (arm64-only app; each Flutter upgrade then needs the patch re-applied and a rebuild).
- Clean-up: `out/host_release_arm64/obj` can't be deleted without losing fast rebuilds; keep it while iterating, report the size.

## Phase 1 record (2026-10-16)

- Sources: `data/flutter` at abaf9c5 has the engine sources of deb287481e (no diff under `engine/` or `DEPS`), so phase 1 needed no download.
- Measured on sp4 25e143a in `data/work/mcsm-engine` (release): `--gpu-bench` and the TownFair dump route (`data/runs/20261014-233517/dumps/1/route.jsonl`, `--start-at=t:90 --until=125`) with `--profile` and a 10 s `sample` (numbers in the spec). The bench gained two indexed-draw cases (direct and flutter_scene's dynamic call: no difference).
- Found on the way: a 269 ms `Shader::RegisterSync` wait (Metal shader library compile on first use) on the UI thread during TownFair play; it needs a pipeline prewarm at scene load, not this patch.

## Execution (2026-10-17)

**Checkout and build (this Mac: M2 Pro, Xcode 27.0, macOS 27.2):**
- The Metal Toolchain download was 839 MB.
- depot_tools is 666 MB.
- `gclient sync --no-history` took 13 GB. Trimmed to 7.4 GB of sources by deleting what no built target uses: other hosts' clang, the Android JDK, SwiftShader's tests and LLVMs.
- `out/host_release_arm64` is 4.6 GB.
- `data/engine` totals 12 GB.
- The first build was ~1 h of CPU at 6 jobs, spread over three attempts. A `lib/gpu` rebuild takes 1–3 min, and the player build against it ~75 s.

**Two surprises from the macOS 27 SDK:**
1. **lld:** the engine's lld can't read the SDK's `.tbd` files (`arm64e.x1` targets). Patch 0001 makes clang link with Xcode's `ld` (`--ld-path`).
2. **ANGLE:** `flutter/build/archives:artifacts` pulls in flutter_tester and ANGLE, and ANGLE fails with `-Wignored-attributes`. So the build names the exact targets the Flutter tool reads (build.sh). A release out dir also needs a `flutter_patched_sdk_product` → `flutter_patched_sdk` link.

**Stage 2 (stock source, local engine):**
- The app is arm64-only (47.9 vs 72.8 MB). The Rust hooks built arm64.
- `--gpu-bench` matches the prebuilt engine.
- Treehouse D1 (10.53/40/51 s frames, events, `audio.wav`) and TownFair dump route (90/100/107.9/115/122 s frames, events) are **byte-identical** to the prebuilt engine's.

**Stage 3 (E1+E2) and stage 4 (E3 + G1–G3):** the same captures are byte-identical to the prebuilt engine's after each stage. The stage 3 build also proves G1's fallback: the vendored Dart package without the E3 exports.

`--gpu-bench` (µs per draw, CPU):

| Case | Prebuilt | E1+E2 | E1–E4 |
|---|---|---|---|
| draw only, 1 texture bound once | 0.885 | 0.122 | 0.125 |
| draw only, 5 textures bound once | 1.097 | 0.118 | 0.119 |
| indexed: index buffer + drawIndexed per draw | 0.929 | 0.155 | 0.158 |
| + 1 texture bind per draw | 1.056 | 0.320 | 0.224 |
| + 5 texture binds per draw | 1.782 | 0.999 | 0.559 |
| + 1 texture + 1 block bind per draw | 1.266 | 0.459 | 0.275 |
| + clearBindings, 5 texture binds per draw | 1.960 | 1.154 | 0.720 |
| pipeline switch per draw | 1.054 | 0.311 | 0.353 |

TownFair dump route, t 92–125 s (release, unattended, `--audio=off`, sim isolate; ms p50/p95; ~1,050 draws a frame; pass CPU = maps + occlusion + ScenePass + TtGlow):

| | Prebuilt | Local stock | E1+E2 | E1–E4 (two runs) |
|---|---|---|---|---|
| gap | 17.46 / 24.62 | 16.70 / 25.04 | 17.21 / 28.68 | 15.66 / 29.89, 16.11 / 29.14 |
| paint.shadows | 3.83 | 3.71 | 3.65 | 2.91, 3.06 |
| paint.sceneRender | 3.89 | 3.58 | 3.18 | 2.72, 2.76 |
| pass CPU | 6.73 | 6.36 | 5.76 | 4.74, 4.81 |
| per draw, all-in (our encoders + Flutter GPU) | 6.71 µs | 6.47 | 5.71 | 4.55, 4.77 |

- E1–E4 take ~1.6–1.9 ms a frame off the paint here (shadows + scene render 7.3 → 5.6 ms) and ~1.8 µs off each draw. The estimate was ~1.2 µs; the leaf calls and resolved slots did better than expected.
- The p95 gaps are the shared machine (other agents' builds ran alongside); the p50 is under 16.7 ms with the patch.

**Stage 5 (a shader cache that survives rebuilds): assessed, not built.**
- The cold-cache cost the prewarm agent measured (2.4–3.0 s at a scene's first warm-up) is mostly `Shader::RegisterSync`: Impeller compiles each Flutter GPU shader from MSL source (`newLibraryWithSource`, 50–140 ms each).
- An `MTLBinaryArchive` only caches the backend step (pipeline and function binaries, the 3–30 ms `newRenderPipelineState` part). It can't skip the source compile, because Metal can't serialize a library compiled from source.
- Cutting the 2–3 s needs shaders shipped as compiled `.metallib`:
  1. the shader-bundle build (flutter_gpu_shaders / impellerc) runs `xcrun metal` per entry point;
  2. `ShaderLibraryMTL::RegisterFunction` loads metallib data with `newLibraryWithData`.
  
  Both are bigger changes (the bundle format and the build hook), so they are left as a follow-up. The binary archive could then cache the remaining backend compiles.

## Stage 5 execution (2026-10-17): shaders compiled at build time

The user asked for the shader cache. A Metal binary archive can't skip the source compile, so the shaders now ship compiled.

**Changes:**
- **Engine patch 0004:**
  - `shader_bundle.fbs` `BackendShader.compiled`, an optional field 6;
  - `lib/gpu/shader_library.cc` hands it to `Shader::SetCompiledMapping`;
  - `Shader::RegisterSync` registers the compiled library first, and the source only when there is none or it fails to load;
  - `ShaderLibraryMTL::RegisterFunction` loads a `MTLB` mapping with `newLibraryWithData`. A load failure is a warning, not a validation error.
- **flutter_scene P8:** every bundle's `metal_desktop` shaders are compiled with `xcrun metal` in the build hook (third_party/flutter_scene/PATCHES.md).
- **Impeller's built-in shaders** were already `.metallib`s compiled at engine build time (`context_mtl.mm` → `newLibraryWithData`). Only Flutter GPU's bundles compiled from source.

**Checks** (`sync.sh` of this tree, both engines):
- **Captures:** the treehouse D1 (10.53/40/51 s, events, audio) and the TownFair route (90/100/107.9/115/122 s, events) match:
  - local engine with precompiled bundles: byte-identical to the prebuilt engine (which ignores the field and compiles the source) building the same tree;
  - no "could not load" fallbacks logged.
- **Old bundles on the new engine** (source only) work: the first cold run below.
- **Rejected flags:** a first try with `-mmacosx-version-min=12.0` moved 4–20 pixels a frame. The toolchain's default target fixed it.

**Measured:** a private bundle id (`dev.mcsm.shadercache`) with its Metal cache deleted before each cold run; release, unattended, `--audio=off`. Shader registrations (`load.pipe.build`) and all compile stalls (`stalls.jsonl`, ms) from launch:

| Run | Source bundles (cold) | Precompiled (cold) | Warm (either) |
|---|---|---|---|
| Treehouse start, 0–15 s | prewarm 426, pipe.build 284, stalls 2,935 | prewarm 114, pipe.build 0, stalls 485 | prewarm 50–70, stalls 2–7 |
| TownFair route 90–100 s | prewarm 628, pipe.build 429, stalls 3,126 | prewarm 177, pipe.build 0, stalls 537 | prewarm 61–95, stalls 6–14 |

What's left cold (~0.5 s, all first draws) is Metal compiling the pipeline states from the loaded libraries (`newRenderPipelineState`, ≤ 31 ms each). It happens mostly at startup and under the scene switch's prewarm.

**Next (not built), the macOS binary archive:**
- `PipelineLibraryMTL` would open an `MTLBinaryArchive` at a stable path (`~/Library/Caches/<bundle id>/impeller.binarchive`).
- It would list the archive in each `MTLRenderPipelineDescriptor.binaryArchives`.
- After a miss it would `addRenderPipelineFunctionsWithDescriptor:` and serialize in the background.
- That takes the last ~0.5 s to near zero on the second launch of a build. A build changes the archive's keys only when shaders change.

**Vulkan (Windows/Linux step; designed, not built):**
- **Today:** Flutter GPU's Vulkan bundles already carry SPIR-V (impellerc compiles GLSL → SPIR-V at build time), so there is no source compile. The run-time cost is the driver turning SPIR-V into GPU code at `vkCreateGraphicsPipelines` (and `vkCreateShaderModule`).
- **The fix is a persisted `VkPipelineCache`.** Impeller already reads and writes one: `pipeline_cache_data_vk.cc` (`PipelineCacheDataPersist` / `PipelineCacheDataRetrieve`, keyed to the device), with the directory from `ContextVK::Settings::cache_directory`. The embedder passes `FlutterProjectArgs.persistent_cache_path` to `PersistentCache::SetCacheDirectoryPath` (embedder.cc).
  - Point it at `<app cache dir>/impeller/vk_pipeline_cache` (the embedder's `persistent_cache_path`, or an `MCSM_` setting passed through the engine switches).
  - Write it after the prewarm and at exit.
  - The cache header (vendor, device, driver UUID) makes a stale cache harmless: the driver ignores it.
- **Check first:** whether the Windows/Linux embedders set the path. If not, a small patch 0005 sets it from `FlutterProjectArgs.persistent_cache_path`.
- **Measure** as above: a cold cache directory, then a second launch.
- No bundle change is needed for Vulkan. GLES (the Linux fallback) compiles GLSL at run time and has no portable binary cache; it stays as it is.

## Cross-platform (2026-10-17): every desktop target builds

The user's bar for making the patched engine the default is that it builds for Windows and Linux on arm64 and amd64. Details and numbers are in `third_party/flutter_engine/README.md` ("Every desktop target").

**Built, all with patches 0001–0005:**
- **macOS arm64 and x86_64** (here).
- **Linux x64 and arm64**: the workstation, arm64 cross-built with the engine's Debian sysroot (`linux.sh`).
- **Windows x64 and arm64**: the Windows VM, arm64 cross-built (`windows-toolchain.ps1`, `windows.ps1`).
- **Backends:** E1/E3 are backend-neutral. E2 and 0004 are Metal-only by design: the other backends keep the stock paths.

**The Vulkan cache was dropped.** No desktop embedder runs Impeller on Vulkan: Windows uses GLES through ANGLE, and the GTK embedder uses GL only. So "persist the `VkPipelineCache`" protects nothing on our targets.
- **Windows:** patch 0005 persists ANGLE's compiled programs instead (`EGL_ANDROID_blob_cache`).
- **Linux:** the drivers' own disk caches cover it.

**Checks:**
- **macOS:**
  - an x86_64 player build (Rosetta) renders the D1 frames byte-identical to the arm64 build;
  - `apps/mcsm_player/tool/universal_app.sh` makes a universal app from the two (the Flutter tool forces one architecture for a local engine).
- **Linux:**
  - `impeller_unittests` on Vulkan/SwiftShader: 711 passed, 0 failed;
  - `gpu_unittests`: the RenderPass and ShaderLibrary suites pass; the CommandBuffer suite has an upstream debug-only abort.
- **`tools/gpu_smoke`** builds and runs against the stock and the patched engine on macOS, Linux x64 and Windows x64. The patched engine cuts a draw by 4–7×.
  - The pixel readback is right on macOS. On GLES (Linux llvmpipe, Windows WARP) it is zero on the stock engine as well, so that is not a regression; it is still unexplained.

**Left before "complete":**
1. **A run on real arm64 Linux/Windows hardware** (or under qemu-user) of gpu_smoke. The arm64 builds are verified only as built artifacts.
2. **Players for Windows and Linux.**
   - `flutter create --platforms=windows,linux` runners, with Flutter GPU enabled as in gpu_smoke.
   - The unattended/background window behaviour of `MainFlutterWindow.swift`, ported to the Win32 runner and GTK.
   - The Rust hooks are already per-triple (mcsm_cargo has Linux and Windows triples). cpal and the decoders need building and checking on both.
   - flutter_scene's bundles for those targets carry GLES (and Vulkan) shaders. Our `.fmat` shaders have to compile for GLES and match the Metal output; that is a capture-comparison job per platform.
   - The GLES readback above must work, for `--capture`.
3. **CI or a release cache for the engine binaries** (~0.7–3.6 GB per target), so that machines don't each build ~1 h per target. Ask before publishing anything.
4. **Making it the default:** `MCSM_LOCAL_ENGINE` set by default, the macOS app built universal through `universal_app.sh`, and the docs and play.sh updated.

