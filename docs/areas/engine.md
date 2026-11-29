# Engine: the patched Flutter engine, the scene layer and the platforms

## What it is

The port draws through our own renderer on Flutter GPU (Impeller), on our own patched Flutter engine where one is installed.
macOS renders with Metal; Windows and Linux with Vulkan (a GLES-only device can't play).
The player builds and runs on macOS (arm64, x86-64), Linux (x64, arm64) and Windows (x64, arm64); arm64 Linux and Windows are build-only.

## Code

- prismarine's `third_party/flutter_engine`, `third_party/flutter_gpu` and `tools/gpu_smoke` (its `docs/areas/engine.md`): the engine patches with the scripts that build, package and fetch a release and `RELEASE` (the current release tag); the Dart side of Flutter GPU with its patches (`PATCHES.md`), which uses the patched engine's exports when present and falls back to the stock calls; and the app that checks Flutter GPU on an engine and platform. mcsm reads them from the pinned prismarine checkout (`dart tools/pin.dart checkout`); `apps/mcsm_player` and `packages/mcsm_look_scene` override `flutter_gpu` with the pinned `third_party/flutter_gpu`.
- `prismarine engine --app=apps/mcsm_player` fetches the release of mcsm's pin into the engine directory; `prismarine env --app=apps/mcsm_player` prints the Flutter SDK, the pub cache and the engine for a shell, and the gate takes them from it.
- `apps/mcsm_player/{macos,linux,windows}` — the runners.
- `tools/pin.dart` — the pin of prismarine, the toolkit repository that holds `prismarine_kept`, `prismarine_snap`, `prismarine_math`, `prismarine_jobs`, `prismarine_cargo`, `prismarine_pad`, `prismarine_frame`, `prismarine_loop`, `prismarine_debug`, `prismarine_scene`, `prismarine_audio`, `prismarine_audio_out`, `prismarine_shaders`, `prismarine_render`, `prismarine_assets` and `prismarine_replay`, the lints, the machine locks and the patched engine.

## How it works

### The scene layer

- Flutter ≥ 3.47 is required; the project uses Flutter 3.47.7 stable (Dart 3.13) from `data/flutter`.
- The renderer (prismarine's `prismarine_render` with `mcsm_look_scene`'s assets) draws every frame from the game's state and the cooked programs. The player's scene hosts hold no nodes; a host is the lifecycle of a shown 3D scene.
- prismarine's `prismarine_scene` (its `docs/areas/scene.md`) gives the player the screen copy of the frame history, the engine's backend and feature bits for the log line and a build hook that builds its shader bundle in the app's build. The runner's `onGpuSubmit` feeds the GPU pass log.
- S1's meshes are cooked into each scene's pools from the GLBs as the old look's import packed them (`tools/mcsm`'s `cook_geometry.dart`), and they draw in pulled form only; the engine GLSL that S1's cooked programs include is in `mcsm_look_scene/shaders/scene/` (flutter_scene 0.24.3's files, MIT).

### The patched engine

- The patches cut Flutter GPU's per-draw cost (pipeline cache, retained bindings, slot binds, shared command buffers, direct texture writes), load precompiled Metal shaders, allow mixed colour-attachment formats and a larger Dart new generation in release builds, add viewport arrays, MRT and first-instance draws, and bring Impeller on Vulkan to the Windows and Linux embedders.
- Since mcsm9 they add what S2's frame needs, on Metal and Vulkan only (GLES refuses them): the formats Metal and Vulkan share (float, integer, signed, 10-bit, BC), 2x MSAA, 2D array, 3D and cube-array textures, texture views of mip levels and layers, depth-only render targets and sampled depth, layered passes (the vertex stage picks the layer), indirect draws and dispatches, storage buffers in render passes, compute pipelines with storage buffers and images, whole sampler states (comparison, borders, LOD clamps) and samplers bound apart from textures, texel buffers (with image atomics, whose Metal companion buffer takes an index after the shader's uniform and storage buffers), half, normalized and packed vertex formats with step rates, draw parameters and clip distances, copies between mips and slices, mip generation over layers, and impellerc's per-block uniform limit of 64 KB (Direct3D 11's) with per-shader bundle targets and per-shader options for Metal (preserved invariance, IEEE math) and for spirv-opt (off: its folds aren't IEEE-exact); S2's bundles use only preserved invariance.
- Since mcsm10 they add what our own renderer needs ([specs](../superpowers/specs/2026-11-11-own-renderer-design.md)), on Metal and Vulkan: vertex stages without inputs; resources a stage declares but never reads are marked in the bundle and bind as no-ops (pulled pixel stages declare the vertex stage's row buffers; Metal's driver crashed on them, and on Vulkan they took the other stage's binding); 128 bindings per Vulkan pipeline; storage, texel, texture and sampler bindings sent to Metal only when they change (uniforms already were); indirect draws as leaf calls; texture views in a target's sRGB twin format (`Texture.makeView(format:)`; on Vulkan only 8-bit colour render targets, created mutable-format); and the framebuffer blend pipelines build again (the 15 validation errors at every start since mcsm9 came from mcsm9's own impellerc patch). Feature bit 4096; `mcsmEngine10` in flutter_gpu.
- Since mcsm11 (patch 0028 and the Dart patch `dart/0002`): a Flutter GPU wrapper can leave its native object at once (`InternalFlutterGpu_PrismarineDetach` since prismarine1), which flutter_gpu G15 uses to release a command buffer and its passes at submit and make the Dart objects again, and the VM collects at the player's idle point (`Dart_PrismarineIdle` through `InternalFlutterGpu_PrismarineGcIdle`; [perf](perf.md) "GC pacing"). Feature bit 8192; without it the fork and the player behave as on mcsm10.
- Since mcsm9 Impeller's text-shadow cache reuses a blurred text only for the same content, style and sub-pixel position, so captures are a pure function of the game state without a workaround.
- S2's shader bundles need the engine's own impellerc (the SDK's refuses large uniform blocks and storage resources): `prismarine env` exports it as `PRISMARINE_IMPELLERC`, which prismarine_shaders reads.
- Per draw, the engine's CPU cost went from about 2 µs (stock) to about 0.6 µs; frames are byte-identical on stock and patched engines.
- `prismarine run --app=apps/mcsm_player` and `prismarine build` build on the patched engine of the player's `prismarine.yaml` on macOS, Linux and Windows, fetched or built; `--stock` builds on Flutter's own.
- `prismarine engine --app=apps/mcsm_player` downloads the release in the pinned prismarine's `RELEASE` from `$PRISMARINE_ENGINE_REPO`, prismarine's repo (prismarine1 on; mcsm11 and older are in `$MCSM_ENGINE_REPO`), six targets with SHA-256 sums; the current release is prismarine1. The machine's Flutter SDK, pub cache and engine directory are `~/.prismarine/flutter`, `pub-cache` and `engine`; on the Mac they are links to `$MCSM_DATA/flutter`, `pub-cache` and `engine`, and the prismarine command gives their resolved paths (prismarine's `docs/areas/cli.md`).
- An app built on the patched engine is single-architecture; `prismarine build macos --universal --app=apps/mcsm_player` makes a universal macOS app.
- Profile and debug builds run on the patched engine's out folder of their mode (`prismarine engine build --mode=profile|debug`), so a debug run and the gate's integration test load the pulled passes and our own programs as a release build does; `prismarine env` exports their flags as `PRISMARINE_ENGINE_PROFILE_ARGS` and `PRISMARINE_ENGINE_DEBUG_ARGS`.
- Each Flutter upgrade needs the patches re-applied and a rebuild; patch author lines are neutral.

### Backends per platform

- macOS: Metal; Impeller's composite buffers are protected by the player's frame limiter (`MetalFrameLimiter`, `prismarine_loop`).
- Windows and Linux: Vulkan where a device works. GLES is not supported: the engine still falls back to it (ANGLE on Windows, `PRISMARINE_RENDERER=gles` to force it; `MCSM_RENDERER` is read too), but the player refuses to play there (the renderer needs Metal or Vulkan), and nothing of ours is built or checked for it; the engine and the player log which backend runs and its feature bits.
- Shader bundles carry SPIR-V next to GLSL ES 3.00 on Windows and Linux.
- On GLES, `asImage().toByteData()` of a raw Flutter GPU texture gives zeros; captures read back through a Picture instead.
- The Linux runner gives the Dart UI isolate its own thread (GTK's main thread otherwise ran Dart's frame work late).
- The Windows runner's engine switches reach the engine through patch 0007 (the statically linked CRT reads a copy of the environment).
- A machine with no sound device plays on silent with a warning.

### Cross-platform guarantees

- Events and `audio.wav` are bit-identical on macOS arm64, Linux x64 and Windows x64 for the D1 capture and a full Ep101 replay; route fingerprints and corpus fingerprints match Mac and Linux.
- Frames differ only by GPU rounding; compare every frame, not one, when checking a backend.
- A slice made on Linux is byte-identical to one made on the Mac, except S2's Metal bundles, which carry compiled libraries only when sliced on a Mac.

### prismarine

- The pubspecs depend on the prismarine packages through git, at one pinned commit and with the URL `https://prismarine.invalid/prismarine.git`.
- The URL has no account in it. Each machine maps it to a real repository in its global git config with `dart tools/pin.dart map <source>`. The script imports no package, so it runs before anything is resolved.
- The Mac maps it to its local prismarine repository. The workstation maps it to the private GitHub repository. The corpus container maps it to the bare repo `$MCSM_WS_ROOT/corpus/prismarine.git`, which `corpus_ws.dart` fills with the pinned commit before each run.
- `dart tools/pin.dart <commit>` moves the pin in every pubspec, then resolves the root, `apps/mcsm_player`, `packages/mcsm_audio_out` and `packages/mcsm_look_scene`, which updates the tracked lock files.
- `dart tools/pin.dart link <checkout>` writes a gitignored `pubspec_overrides.yaml` into every resolution root for work across both repositories, with the pubspec's own overrides after prismarine's; a `flutter_gpu` override of the pin takes the checkout's `third_party/flutter_gpu`. It leaves out the Flutter packages of prismarine in a pure-Dart root. The tracked lock files then hold local paths; `dart tools/pin.dart unlink` and pub get restore them before a commit.
- mcsm pins only a prismarine commit that is in prismarine's `main`. `dart tools/pin.dart check` fails unless the pin is in the `main` of the mapped source and pub resolved the tree to it, without a link. The land gate runs it.
- `tools/lint` depends on `prismarine_lint`, the lints in prismarine's `tools/lint`, at the same pin. `dart tools/lint/lint.dart <lint>` runs one of them with mcsm's settings ([testing](testing.md) "Code checks").
- `tools/profiler` depends on `prismarine_profiler`, the heap and allocation profiler in prismarine's `tools/profiler`, at the same pin. `dart tools/profiler/profiler.dart <tool>` runs one of its tools, `observe` among them ([perf](perf.md) "Code").
- The heavy-job and measure locks of a machine are prismarine's private `machine/heavy.sh` and `measure.sh`, shared by both repositories. The coordinator's `heavy.sh` and `measure.sh` call them. The Wine and VM locks stay in mcsm.

### Machines

- A Linux workstation with an NVIDIA RTX GPU and Docker runs Linux builds (container `mcsm-linux-player` from `apps/mcsm_player/tool/linux/Dockerfile`), real-GPU Linux runs under a headless compositor, the Wine oracles and the corpus; scripts reach it through `MCSM_WS_HOST` and `MCSM_WS_ROOT`.
- A Windows VM on the workstation builds the Windows player; a Windows laptop with an Intel UHD 620 (`MCSM_TABLET_HOST`) runs real-GPU Windows checks, unattended, treated like a VM.
- S2 on Windows ran first on 2026-11-16, on that laptop's Vulkan (mcsm11): the plan replay of ep201's free walk draws its 565 passes, and its back buffer is the RTX 4060 Ti's within rounding (a fifth of the bytes a level off, the frame the same to the eye). At the plan's 3600 × 2074 the UHD 620 takes ~196 ms of GPU time a frame and the record ~18 ms. Until then the shader index found no shader on Windows (it split listed paths on `/`). Real play ran there on 2026-11-19 (Ep202's recorded route with the game's Lua and audio, no fault of ours): the UHD 620 takes ~64 ms of GPU a frame in the damaged town and ~299 ms on the menu's key art at the route's 3600 × 2070, and ~50 ms still at a 25 % render scale with ambient occlusion and depth of field off, so it is a machine for Windows and Vulkan correctness (deterministic captures), not for S2 timings; its first run of a build made 266 pipeline states in 2.9 s (~11 ms each), the next 268 in 0.1 s from Impeller's disk pipeline cache.
- Exact commands, paths and accounts for these machines are in the private repo (`private/machines/`); scripts read the settings from the environment or `private/config/` via `private/oracle/private_env.sh` or `private/oracle/machine_config.dart`.

## How to check it

- prismarine's `tools/gpu_smoke` on each engine and platform after an engine change.
- Captures byte-identical on the stock, the previous and the new engine (D1 and the capture sets, [testing](testing.md)).
- On Vulkan, the validation layer must stay clean (gpu_smoke, treehouse real time, Ep101 routes).
- Windows and Linux builds and the cross-arch checksums are not checked by CI while it is paused; check changes on those paths on the workstation or the Windows VM by hand.

- Intel's UHD 620 Vulkan driver (the tablet, 31.0.101.2140) keeps NaN and Inf in shaders and drops the addition of a literal +0 (−0 + 0 stays −0), with or without `SignedZeroInfNanPreserve` and the float-controls extension; spirv-opt does the same fold in the shipped bundles on every GPU, so gpu_smoke's IEEE check fails only on NaN or Inf and reports the −0 case.

## Open items

- Vulkan's per-command-buffer and per-pass CPU cost is higher than GLES on the UHD 620.
- Bounding frames in flight in the embedder would make the Dart frame limiter unnecessary.
- A Metal binary archive for the remaining pipeline-state compiles at first use.
- Our renderer's pulled passes still work around what mcsm10 fixed: pulled vertex stages keep a float input of 0–191 and pulled pixel stages read their material from a 64 KB uniform block; both can go now.
- S2's sRGB twins can go with mcsm10's sRGB views: S2 draws and samples several targets through sRGB views, so each such target has a twin the runner copies bytes to and from through a buffer (`runner_srgb.dart`); at the owner's 3600 × 2074 window those copies are 0.47 and 0.83–0.92 ms of GPU time a frame on the reference Mac (dump 5's shot) and the twins and their staging buffer hold ~120 MB, and FinalResolve could draw straight into the presentation texture ([perf](perf.md) "Open items").
- Vulkan's 8-bit colour render targets are mutable-format since mcsm10 (for sRGB views); whether that costs a driver its compression (the UHD 620's) is unmeasured.
- For the next engine batch: Impeller's Vulkan device enables `VK_KHR_shader_float_controls` when it has it (two lines in `capabilities_vk`: an optional device extension). A module that declares `SPV_KHR_float_controls` needs it enabled on a Vulkan 1.1 context; tried on the tablet, it changes nothing there (below).
- The workstation keeps its engine objects now (both Linux out dirs, 1.7 GB), so the next Linux build is incremental; the Windows build VM's are kept too. The VM's clock jumped back eight hours during the mcsm11 build without harm (no build file changed).
- Release prismarine1 (prismarine's first): patch 0029 and the Dart patch `dart/0003` add the old-space call (`Dart_PrismarineOldSpace` through `InternalFlutterGpu_PrismarineOldSpace`: a mark started now, or a young collection and a mark-compact with the VM's page cache emptied) and `InternalFlutterGpu_PrismarineHeap` (the isolate group's old- and new-space use and capacity), feature bit 16384 (flutter_gpu G16); patch 0030 and `dart/0004` give every export and flutter_gpu's Dart names their prismarine forms (`prismarineGcIdle`, `prismarineOldSpace`, `prismarineHeap`, `PrismarineSampler`, `DeviceBuffer.prismarineRelease`; the runners look up `InternalFlutterGpu_PrismarineFeatures`), so a player of this commit on an older engine runs on the stock paths. The player compacts at a switch's hold and writes the old space's figures to the run trace ([perf](perf.md) "Memory over an episode"). Without it the old space keeps its capacity at its peaks (Ep205's route: 3.4 GB of capacity for 1.9 GB live).
- For the next engine batch: stencil texture views (Metal's X32_S8 view of D32S8, Vulkan's stencil-aspect view), so S2's depth reduction reads the stencil from the depth target and the `stencilCopy` pass made only for it goes (0.2 ms at the owner's window, [perf](perf.md) "Open items"); encoder labels in release builds (Impeller sets them under IMPELLER_DEBUG only), so a GPU trace names S2's passes without the pass log; GPU timestamps per pass in Flutter GPU (Metal's counter sample buffers, Vulkan's `vkCmdWriteTimestamp`), so the renderer times its passes on both backends itself: on the workstation Nsight Systems doesn't start the player (it stops before the engine names its renderer, with or without Vulkan tracing), and Vulkan's completion callbacks arrive in batches, so command buffers per pass don't time passes there.
- For the next engine batch: the Dart patch `dart/0003` holds a finished mark asked for by `Dart_PrismarineOldSpace(1)` only against `Dart_PrismarineIdle`'s finalize. The VM's other finalize paths still end it as a sweep (`MarkSweep(finalize)` 1.4–2.0 s before the compaction at Ep201's treasure-room switch, in each of seven replays with the early mark), so the compaction marks again (650–920 ms). Gating those paths on the same held flag keeps the mark for the compaction ([perf](perf.md) "GC pacing").
- Neither Linux nor Windows has been played by hand.
- Debug out folders: all six targets are built from prismarine1's patches (the Mac's `host_debug_arm64` and `host_debug`, the workstation's `host_debug` and `linux_debug_arm64`, the build VM's `host_debug` and `host_debug_arm64`) and packed as `-debug` archives, with prismarine1's two arm64 archives packed again with the whole `sky_engine` (they carried only its `lib/_embedder.yaml`; prismarine acf3683); the owner published them into prismarine1 (2026-11-29), so `prismarine engine fetch` takes the debug archive with the release. A fetched release with its debug archive built and ran the player on the Mac; on Linux and Windows no debug player has run yet, and whether the arm64 archives' missing `sky_engine` broke an app build there is unchecked. `prismarine build --stock` builds on Flutter's own engine, which the player refuses.
- S2's additions: a texture view tracks its own subresources' layout on Vulkan, which holds while views rest in shader-read between passes; storage buffers and indirect draws aren't recorded into draw lists; a 3D texture is no render target and gets no Vulkan mip generation; Metal has no sampler LOD bias; storage-image format support and the vertex attribute divisor are per device; first-instance draws (0012) assume a step rate of one.
