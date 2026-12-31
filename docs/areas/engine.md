# Engine: the patched Flutter engine, the scene layer and the platforms

## What it is

The port draws through our own renderer on Flutter GPU (Impeller), on our own patched Flutter engine. macOS renders
with Metal, Windows and Linux with Vulkan; a GLES-only device cannot play. The player builds and runs on macOS (arm64,
x86-64), Linux (x64, arm64) and Windows (x64, arm64); arm64 Linux and Windows are build-only.

## Code

- prismarine's `third_party/flutter_engine`, `third_party/flutter_gpu` and `tools/gpu_smoke` (its
  `docs/areas/engine.md`): the engine patches with the scripts that build, package and fetch a release and `RELEASE`
  (the current release tag); the Dart side of Flutter GPU with its patches (`PATCHES.md`), which uses the patched
  engine's exports when present and falls back to the stock calls; and the app that checks Flutter GPU on an engine and
  platform. mcsm reads them from the pinned prismarine checkout (`dart tools/pin.dart checkout`); `apps/mcsm_player`
  and `packages/mcsm_look_scene` override `flutter_gpu` with the pinned `third_party/flutter_gpu`.
- `apps/mcsm_player/prismarine.yaml` gives the player's engine release (`engine:`) and Flutter version.
- `apps/mcsm_player/{macos,linux,windows}`: the runners.
- `tools/pin.dart`: the pin of prismarine, the toolkit repository that holds `prismarine_kept`, `prismarine_snap`,
  `prismarine_math`, `prismarine_jobs`, `prismarine_cargo`, `prismarine_pad`, `prismarine_frame`, `prismarine_loop`,
  `prismarine_debug`, `prismarine_scene`, `prismarine_audio`, `prismarine_audio_out`, `prismarine_shaders`,
  `prismarine_render`, `prismarine_assets` and `prismarine_replay`, the lints, the machine locks and the patched engine.

## How it works

### The scene layer

- Flutter ≥ 3.47 is required; the project uses Flutter 3.47.7 stable (Dart 3.13) from `data/flutter`.
- The renderer (prismarine's `prismarine_render` with `mcsm_look_scene`'s assets) draws every frame from the game's
  state and the cooked programs. The player's scene hosts hold no nodes; a host is the lifecycle of a shown 3D scene.
- prismarine's `prismarine_scene` (its `docs/areas/scene.md`) gives the player the screen copy of the frame history,
  the engine's backend and feature bits for the log line and a build hook that builds its shader bundle in the app's
  build. The runner's `onGpuSubmit` feeds the GPU pass log.
- S1's meshes are cooked into each scene's pools from the GLBs as the old look's import packed them (`tools/mcsm`'s
  `cook_geometry.dart`) and draw in pulled form only. The player cooks those that a mod borrows
  ([pipeline](pipeline.md) "Cooking"). The engine GLSL that S1's effects include is in
  `mcsm_look_scene/shaders/effects/bodies/scene/` (flutter_scene 0.24.3's files, MIT).

### The patched engine

The release in use is prismarine21 (`engine-deb287481e3c-prismarine21`: prismarine20 with 0058, the folder of the Vulkan
pipeline cache on Windows for a user name outside of ASCII, [state](../memory/state.md) "Live data"), a release and a
debug archive for each of the six targets. Flutter's own engine is refused by the player. Each Flutter upgrade needs the patches applied again
and a rebuild; patch author lines are neutral. prismarine's `third_party/flutter_engine/README.md` lists every patch.

- Per draw cost: a pipeline cache, retained bindings, slot binds, shared command buffers and direct texture writes cut
  the engine's CPU cost per draw to about 0.6 µs, against about 2 µs stock. Frames are byte-identical on stock and
  patched engines. The patches also load precompiled Metal shaders, allow mixed colour-attachment formats and a larger
  Dart new generation in release builds and add viewport arrays, MRT and first-instance draws. They bring Impeller on
  Vulkan to the Windows and Linux embedders.
- S2's frame (mcsm9 on, Metal and Vulkan only; GLES refuses them): the formats Metal and Vulkan share (float, integer,
  signed, 10-bit, BC), 2x MSAA, 2D array, 3D and cube-array textures, texture views of mip levels and layers,
  depth-only render targets and sampled depth, layered passes (the vertex stage picks the layer), indirect draws and
  dispatches, storage buffers in render passes, compute pipelines with storage buffers and images, whole sampler states
  (comparison, borders, LOD clamps) and samplers bound apart from textures, texel buffers (with image atomics, whose
  Metal companion buffer takes an index after the shader's uniform and storage buffers), half, normalized and packed
  vertex formats with step rates, draw parameters and clip distances, copies between mips and slices, mip generation
  over layers. The engine's impellerc gets a per-block uniform limit of 64 KB (Direct3D 11's), per-shader bundle targets and
  per-shader options for Metal (preserved invariance, IEEE math) and for spirv-opt (off: its folds are not
  IEEE-exact). S2's bundles use only preserved invariance.
- Our renderer (mcsm10 on, [spec](../superpowers/specs/2026-11-11-own-renderer-design.md)): vertex stages without
  inputs; resources a stage declares but does not read are marked in the bundle and bind as no-ops (Metal's driver
  crashed on them and on Vulkan they took the other stage's binding); 128 bindings per Vulkan pipeline; storage,
  texel, texture and sampler bindings sent to Metal only when they change; indirect draws as leaf calls; texture views
  in a target's sRGB twin format (`Texture.makeView(format:)`; on Vulkan only 8-bit colour render targets, created
  mutable-format). Feature bit 4096; `mcsmEngine10` in flutter_gpu.
- Impeller's text-shadow cache reuses a blurred text only for the same content, style and sub-pixel position, which
  makes captures a pure function of the game state.
- The garbage collector (patch 0028 and `dart/0002`, feature bit 8192): a Flutter GPU wrapper can leave its native
  object at once (`InternalFlutterGpu_PrismarineDetach`), which flutter_gpu G15 uses to release a command buffer and its
  passes at submit. The VM collects at the player's idle point (`Dart_PrismarineIdle` through
  `InternalFlutterGpu_PrismarineGcIdle`; [perf](perf.md) "GC pacing").
- The old space (patch 0029 and `dart/0003`, feature bit 16384, flutter_gpu G16): `Dart_PrismarineOldSpace` through
  `InternalFlutterGpu_PrismarineOldSpace` starts a mark now, or runs a young collection and a mark-compact with the VM's
  page cache emptied; `InternalFlutterGpu_PrismarineHeap` gives the isolate group's old- and new-space use and capacity.
  `dart/0005` keeps a held mark on every finalize path of the VM (the allocation and promotion checks, the marker's
  interrupt and `Dart_NotifyIdle`). Patch 0031 and `dart/0006` add rounds of incremental compaction
  (`InternalFlutterGpu_PrismarineEvacuate`, flutter_gpu G18, feature bit 32768). The player writes the old space's
  figures to the run trace ([perf](perf.md) "Memory over an episode"). Without compaction the old space keeps its
  capacity at its peaks (Ep205's route: 3.4 GB of capacity for 1.9 GB live).
- Names (patch 0030 and `dart/0004`): every export and flutter_gpu's Dart names have their prismarine forms
  (`prismarineGcIdle`, `prismarineOldSpace`, `prismarineHeap`, `PrismarineSampler`, `DeviceBuffer.prismarineRelease`;
  the runners look up `InternalFlutterGpu_PrismarineFeatures`). A player of this tree on an older engine runs on the
  stock paths.
- HDR: patch 0032 adds macOS HDR surfaces (`-[FlutterViewController setPrismarineHeadroom:]`, feature bit 65536). Patch
  0033 adds Windows HDR (`FlutterDesktopViewSetPrismarineHdr` and `FlutterDesktopViewGetPrismarineHdr`:
  R16G16B16A16_SFLOAT backing stores, a swapchain in scRGB or HDR10 drawn by a conversion program, HDR metadata). Patch
  0034 adds Linux HDR on Wayland (`fl_view_set_prismarine_hdr`: the same swapchain on a subsurface over the view). Patch
  0035 maps the R16G16B16A16_SFLOAT backing store format in `VkFormatToImpellerFormat`, which the embedder refused
  before with "Unsupported Vulkan backing store format".
- Linux presentation (patches 0036–0038, `shell/platform/linux` only): 0036 presents every frame on Wayland through the
  subsurface swapchain of 0034, in SDR too and GTK draws nothing per frame. Without a subsurface (X11) GL's texture is
  opaque and drawn after the frame mutex. The present holds no lock that the GTK thread takes and an HDR switch is a
  request the raster thread applies at its next frame. 0037 renders the view at the compositor's fractional scale
  (`wp_viewport`, `wp_fractional_scale_v1`). 0038 presents the subsurface in MAILBOX mode: on mutter's headless monitor
  a FIFO present of a subsurface waited until something else redrew the screen, up to 21 s, while on the TV's HDMI
  output FIFO did not stall in a 90 s run. Patch 0041 (prismarine8) gives the engine a vsync at the monitor's refresh
  rate, which paces the subsurface at one frame a refresh. The reasons and numbers are in [perf](perf.md) "Linux on a
  real display".
- Windows presentation (patch 0050, for prismarine15, the owner's decision of 2026-12-13): the Vulkan swapchain of a
  Windows view presents in FIFO mode with three images while the player paces its steps on whole display frames.
  Before, it took FIFO only while DWM composition was off, which Windows 10 and 11 do not allow. It presented in
  MAILBOX mode: a picture showed at the first refresh after its GPU work ended and a newer one replaced it. On the
  owner's RTX 4060 Ti at 4K and 120 Hz a frame took about 8 ms of the GPU against a refresh of 8.33 ms. The show times
  then drifted against the game times of the steps and the camera shook over Ep102's Redstonia courtyard
  ([perf](perf.md) "Open items"). FIFO shows each picture once and in order. It holds the raster thread back when two
  pictures wait. A picture presented behind a waiting one shows one refresh later than in MAILBOX mode, 8.3 ms at 120
  Hz. The queue stays empty while frames finish within a refresh. With two images the raster thread would wait for
  every refresh before its copy and the GPU would idle until the next frame. `PRISMARINE_VK_PRESENT=mailbox` gives the
  old mode for comparisons. The engine logs `swapchain: FIFO, 3 images` when the mode or count changes. The Linux
  subsurface keeps MAILBOX mode. Not checked: a Windows build of the patch (the Mac checked only the syntax of the
  shared swapchain file), any run on Windows, the image count and the present path (composed or independent flip)
  that the RTX's driver gives, whether `vkQueuePresentKHR` blocks in FIFO mode while it holds the queue mutex that
  Flutter GPU's submits take.
- S2's shader bundles need the engine's own impellerc (the SDK's refuses large uniform blocks and storage resources):
  `prismarine env` exports it as `PRISMARINE_IMPELLERC`, which prismarine_shaders reads.
- Limits of S2's additions: a texture view tracks its own subresources' layout on Vulkan, which holds while views rest
  in shader-read between passes; storage buffers and indirect draws are not recorded into draw lists; a 3D texture is no
  render target and gets no Vulkan mip generation; Metal has no sampler LOD bias; the vertex attribute divisor is per
  device; first-instance draws (0012) assume a step rate of one.
- The root layer's sample count (patch 0049, flutter_gpu G24): the Metal and Vulkan backing stores of the embedder draw
  the root layer at the count that `prismarineRootSampleCount` sets, 1, 2, 4 or 8 and 4 by default, up to the highest
  count of the device. The player's Interface Anti-Aliasing sets it ([player](player.md)). The M2 Pro has 1, 2 and 4
  and the RTX 4060 Ti all four.
- Optional Vulkan features (patch 0046): on a device without `drawIndirectFirstInstance` the pulled buckets draw from
  instance 0 and each binds a view of the cluster buffer from its first cluster, which the runner logs once. S2's
  shadow moments and depth reduction write `rgba16` storage images. Vulkan's capability `StorageImageExtendedFormats`
  needs no feature, but the format R16G16B16A16_UNORM needs its storage feature, which the RTX 4060 Ti and the UHD 620
  have. The player refuses a device without it at the start with a line that gives the format. The renderer line of
  the engine names a missing feature, and `PRISMARINE_VK_FEATURES_OFF` keeps the listed features off for checks
  (`extendedFormatStorage` also reports the extended formats without storage, which the player then refuses).

### Fetching, building and running

- `prismarine engine --app=apps/mcsm_player` downloads the release of the player's `prismarine.yaml` from
  `$PRISMARINE_ENGINE_REPO`, prismarine's repo (prismarine1 on; mcsm11 and older are in `$MCSM_ENGINE_REPO`), six
  targets with SHA-256 sums and their debug archives. `prismarine env --app=apps/mcsm_player` prints the Flutter SDK,
  the pub cache and the engine for a shell and the gate takes them from it. The machine's Flutter SDK, pub cache and
  engine directory are `~/.prismarine/flutter`, `pub-cache` and `engine`; on the Mac they are links to
  `$MCSM_DATA/flutter`, `pub-cache` and `engine` and the prismarine command gives their resolved paths (prismarine's
  `docs/areas/cli.md`).
- `prismarine run --app=apps/mcsm_player` and `prismarine build` build on the patched engine on macOS, Linux and
  Windows, fetched or built. `prismarine build --stock` builds on Flutter's own engine, which the player refuses.
- An app built on the patched engine is single-architecture; `prismarine build macos --universal --app=apps/mcsm_player`
  makes a universal macOS app.
- Profile and debug builds run on the patched engine's out folder of their mode (`prismarine engine build
  --mode=profile|debug`), which lets a debug run and the gate's integration test load the pulled passes and our own
  programs as a release build does. `prismarine env` exports their flags as `PRISMARINE_ENGINE_PROFILE_ARGS` and
  `PRISMARINE_ENGINE_DEBUG_ARGS`.

### Backends per platform

- macOS: Metal. Impeller's composite buffers are protected by the player's frame limiter (`MetalFrameLimiter`,
  `prismarine_loop`).
- Windows and Linux: Vulkan where a device works. GLES is not supported: the engine still falls back to it (ANGLE on
  Windows, `PRISMARINE_RENDERER=gles` to force it; `MCSM_RENDERER` is read too), the player refuses to play there.
  Nothing of ours is built or checked for it. The engine and the player log which backend runs and its feature bits.
- Shader bundles carry SPIR-V next to GLSL ES 3.00 on Windows and Linux.
- On GLES, `asImage().toByteData()` of a raw Flutter GPU texture gives zeros; captures read back through a Picture
  instead.
- The Linux runner gives the Dart UI isolate its own thread: GTK's main thread otherwise ran Dart's frame work late.
- The Windows runner's engine switches reach the engine through patch 0007 (the statically linked CRT reads a copy of
  the environment).
- A machine with no sound device plays on silent with a warning.

### Cross-platform guarantees

- Events and `audio.wav` are bit-identical on macOS arm64, Linux x64 and Windows x64 for the D1 capture and a full Ep101
  replay; route fingerprints and corpus fingerprints match Mac and Linux.
- Frames differ only by GPU rounding; compare every frame, not one, when checking a backend.
- A slice made on Linux is byte-identical to one made on the Mac, except S2's Metal bundles, which carry compiled
  libraries only when sliced on a Mac.

### prismarine

- The pubspecs depend on the prismarine packages through git, at one pinned commit of prismarine's public repository,
  `https://github.com/nk2IsHere/prismarine.git`; every machine and container fetches it from there and pub keeps
  fetched commits in its cache.
- `dart tools/pin.dart <commit>` moves the pin in every pubspec, then resolves the root, `apps/mcsm_player`,
  `packages/mcsm_audio_out` and `packages/mcsm_look_scene`, which updates the tracked lock files.
- `dart tools/pin.dart link <checkout>` writes a gitignored `pubspec_overrides.yaml` into every resolution root for work
  across both repositories, with the pubspec's own overrides after prismarine's; a `flutter_gpu` override of the pin
  takes the checkout's `third_party/flutter_gpu`. It leaves out the Flutter packages of prismarine in a pure-Dart root.
  The tracked lock files then hold local paths; `dart tools/pin.dart unlink` and pub get restore them before a commit.
- mcsm pins only a prismarine commit that is in prismarine's `main`. `dart tools/pin.dart check` fails unless the pin is
  in the `main` of the mapped source and pub resolved the tree to it, without a link. The land gate runs it.
- `tools/lint` depends on `prismarine_lint`, the lints in prismarine's `tools/lint`, at the same pin.
  `dart tools/lint/lint.dart <lint>` runs one of them with mcsm's settings ([testing](testing.md) "Code checks").
- `tools/profiler` depends on `prismarine_profiler`, the heap and allocation profiler in prismarine's `tools/profiler`,
  at the same pin. `dart tools/profiler/profiler.dart <tool>` runs one of its tools, `observe` among them ([perf](perf.md)
  "Code").
- The heavy-job and measure locks of a machine are prismarine's private `machine/heavy.sh` and `measure.sh`, shared by
  both repositories. The coordinator's `heavy.sh` and `measure.sh` call them. The Wine and VM locks stay in mcsm.

### Machines

- A Linux workstation with an NVIDIA RTX GPU and Docker runs Linux builds (container `mcsm-linux-player` from
  `apps/mcsm_player/tool/linux/Dockerfile`), real-GPU Linux runs under a headless compositor, the Wine oracles and the
  corpus; scripts reach it through `MCSM_WS_HOST` and `MCSM_WS_ROOT`. It keeps its engine objects (both Linux out dirs,
  1.7 GB), as the Windows build VM does, which makes the next engine build incremental.
- A Windows VM on the workstation builds the Windows player. A Windows laptop with an Intel UHD 620
  (`MCSM_TABLET_HOST`) runs real-GPU Windows checks, unattended, treated like a VM. It is a machine for Windows and
  Vulkan correctness (deterministic captures), not for S2 timings: at a route's 3600 × 2070 the UHD 620 takes ~64 ms of
  GPU a frame in Ep202's damaged town, ~299 ms on the menu's key art and ~50 ms still at a 25 % render scale with
  ambient occlusion and depth of field off. Its back buffer of Ep201's free walk is the RTX 4060 Ti's within rounding.
  Its first run of a build made 266 pipeline states in 2.9 s (~11 ms each), the next 268 in 0.1 s from Impeller's disk
  pipeline cache.
- The workstation also boots into Windows 11 on its own hardware (the RTX 4060 Ti, 16 threads, 64 GB, the HDR TV at
  3840 × 2160 and 120 Hz), with Visual Studio 2022 and the Build Tools of Visual Studio 2026 beside each other. There
  `prismarine build windows` builds the player natively, 2 min 26 s from a clean tree with every Rust crate and SDL3 and
  45–66 s again. Runs over ssh are in session 0: the player starts there on Vulkan on the RTX and renders, but its
  window shows on no display ([perf](perf.md) "Windows in session 0").
- With two Visual Studios, prismarine_cargo builds a crate's C code with the newest one that has the C++ tools, its
  generator (`Visual Studio 18 2026`; vswhere gives `18` as its product line version) and its own CMake;
  `prismarine doctor` checks that the CMake in use knows that generator (prismarine's `docs/areas/cargo.md`).
- `mcsm game update --season=s2` under Windows on the workstation sliced and cooked Ep201 to Ep205 from the Windows
  installs, with 30,190 shaders in Ep201's bundle as on the Mac: Ep201 69 min (slice 12, shader bundle 43, cook 14),
  Ep202 about 56, Ep203 about 50, Ep204 about 45 min, with 4 impellerc processes and Microsoft Defender scanning. Each
  impellerc is one busy thread for about 8 s a shard and the fixed 4 processes kept the 16 threads at about 28 %. The
  default is now one process per logical processor ([pipeline](pipeline.md)), with byte-identical bundles. The machine
  left Windows before the treasure room and the season's folder were made.
- Exact commands, paths and accounts for these machines are in the private repo (`private/machines/`); scripts read the
  settings from the environment or `private/config/` via `private/oracle/private_env.sh` or
  `private/oracle/machine_config.dart`.

## How to check it

- prismarine's `tools/gpu_smoke` on each engine and platform after an engine change; with `GPU_SMOKE_HDR` it checks
  HDR.
- Captures byte-identical on the stock, the previous and the new engine (D1 and the capture sets, [testing](testing.md)).
- On Vulkan the validation layer must stay clean, with its synchronization validation
  (`VK_KHRONOS_VALIDATION_VALIDATE_SYNC=true`) too (gpu_smoke, treehouse real time, Ep101 routes, S2's towns).
- The cross-arch checksums run in the native job of `test.yml` ([testing](testing.md) "CI"). The player builds on
  Windows and Linux only in `release.yml`, for a tag. Check a change on those paths on the workstation or the Windows VM
  by hand.
- macOS HDR: `$MCSM_DATA/evidence/engine-next/hdr/check.sh` draws extended sRGB 2.0 and 4.0 beside SDR white. On the
  reference Mac's display (2026-12-01) the owner saw both brighter than white; the surfaces hold 1.0, 2.0 and 4.0 as half
  floats on layers with the high dynamic range and a content headroom of 4.
- Linux HDR in a container with Mesa's lavapipe: gpu_smoke with `GPU_SMOKE_HDR` gets HDR on under mutter headless (its
  colour management lists HDR10 and BT.2020 linear and the swapchain takes HDR10) and stays SDR under weston 14 with
  the log line "the swapchain lists no HDR colour space". The validation layer reports only
  `VUID-VkImageCreateInfo-samples-02258`, which comes from gpu_smoke's 2x MSAA target on lavapipe and shows with HDR
  off too. The Linux player turns HDR on and draws under a headless GNOME Shell 50 on the RTX and on the workstation's
  HDR TV, where the owner saw HDR work and HDR went off and on again without errors.
- The old space's rounds, on Ep201's replay to 100 s (route of run 20261129-193704, the Mac in swap): with `dart/0005`
  no `MarkSweep(finalize)` comes between the early mark and the treasure room's compaction, which slides 1,744 →
  1,330 MB in 541 ms. With the rounds (`--gc-rounds=64:95`) the hold compacts nothing and holds 864 ms against
  1,512 ms, 21 rounds at idle points of 12 ms at the median and 79 ms at most, moving 1–50 MB and giving back 2–56 MB
  each, the old space's capacity at 1.26–1.56 GB over 60–85 s against 1.56–1.74 GB with the hold's compaction. With
  pages at most 75 % full, the rounds found only 1–14 MB to move.
- Intel's UHD 620 Vulkan driver (the tablet, 31.0.101.2140) keeps NaN and Inf in shaders and drops the addition of a
  literal +0 (−0 + 0 stays −0), with or without `SignedZeroInfNanPreserve` and the float-controls extension; spirv-opt
  does the same fold in the shipped bundles on every GPU. gpu_smoke's IEEE check fails only on NaN or Inf and reports
  the −0 case.

## Open items

- Vulkan's per-command-buffer and per-pass CPU cost on the UHD 620.
- Bounding frames in flight in the embedder would make the Dart frame limiter unnecessary.
- A Metal binary archive for the remaining pipeline-state compiles at first use.
- FinalResolve could draw straight into the presentation texture.
- Vulkan's 8-bit colour render targets are mutable-format (for sRGB views); whether that costs a driver its compression
  (the UHD 620's) is not measured.
- For the next engine batch:
  - Pipeline states ahead of their draws (0056, proposed): `RenderPass_PrismarinePreparePipeline` asks for the state of a
    pass without a draw and without a wait, feature bit 16777216. Impeller's Vulkan library makes a state on up to four
    worker threads already, but Flutter GPU waits for it on the UI thread. A draw that needs a state which still waits
    in the queue makes it at once itself. The vibrant look makes its states ahead with it ([look](look.md)).
  - prismarine's patch `0049-embedder-root-sample-count.patch` (branch `msaa`, engine branches `prismarine-msaa` on
    the Mac and the workstation, built locally, not released): the root layer's sample count above. The player sets
    it through flutter_gpu G24 and on an engine without the patch the layer stays at 4x.
  - prismarine's patch `0046-vulkan-optional-features-sync.patch` (branch `vkfb`, engine branches `prismarine-vkfb`,
    built locally on the Mac and the workstation, not released): feature bits 524288 (first-instance indirect draws),
    1048576 (every storage image extended format as a storage image) and 2097152 (the engine reports the two),
    Vulkan's storage support per format through `supportsTextureFormat`, `PRISMARINE_VK_FEATURES_OFF`, and the fixes
    of the hazards that the synchronization validation reported: mip generation, render passes that load a colour
    attachment or follow a copy, copies of a texture into a buffer or another texture.
  - prismarine's patches `0043-gpu-kept-draws.patch` (kept draws of every kind with frame tables, feature bit
    262144, flutter_gpu G21) and `0044-vulkan-draw-records.patch` (a kept draw's records on Vulkan, each with a
    descriptor set of its own, drawn from without the bindings), branch `retained-2`. The player's kept draws need
    0043. Built locally on the Mac and the workstation (engine branches `prismarine-retained-2`), not released.
  - prismarine's patch `0040-gpu-unused-uniform-blocks.patch` (branch `vkdepth`, not built yet): impellerc marks a
    uniform block that a stage declares and does not read as `mcsm_unused`, Flutter GPU leaves it out of the
    pipeline's descriptor layout and binds it as a no-op, and a Vulkan draw that gives fewer dynamic offsets than its
    pipeline's uniform buffers is skipped with a log line. Without it such a block took a dynamic uniform buffer at
    binding 0 that no draw bound, and the set was bound without its offset
    (`VUID-vkCmdBindDescriptorSets-dynamicOffsetCount-00359`). NVIDIA's driver 610 on the RTX 4060 Ti segfaulted there
    in every S2 plan replay and in Ep201's play from its first scene, at the depth reduction's second step; Metal and
    the slices' programs had no such block. gpu_smoke's `release_prismarine7.dart` checks it: on prismarine6 its last
    check ends the run on the RTX. The effects avoid such blocks until then ([look](look.md) "Code").
  - Impeller's Vulkan device enables `VK_KHR_shader_float_controls` when it has it (two lines in `capabilities_vk`: an
    optional device extension). A module that declares `SPV_KHR_float_controls` needs it enabled on a Vulkan 1.1
    context; tried on the tablet, it changes nothing there.
  - Stencil texture views (Metal's X32_S8 view of D32S8, Vulkan's stencil-aspect view): S2's depth reduction would read
    the stencil from the depth target and the `stencilCopy` pass made only for it goes (0.2 ms at the owner's window,
    [perf](perf.md) "Open items").
  - Encoder labels in release builds (Impeller sets them under IMPELLER_DEBUG only), for a GPU trace that identifies
    S2's passes without the pass log.
  - GPU timestamps per pass in Flutter GPU (Metal's counter sample buffers, Vulkan's `vkCmdWriteTimestamp`), for the
    renderer to time its passes on both backends itself. On the workstation Nsight Systems does not start the player (it
    stops before the engine logs its renderer, with or without Vulkan tracing) and Vulkan's completion callbacks arrive
    in batches, which keeps command buffers per pass from timing passes there.
- Not checked for prismarine4's HDR: the HDR present on Windows (no Vulkan device in the build VM, offscreen runs on the
  workstation under Windows); scRGB on Linux (mutter offers no extended sRGB linear); X11 stays SDR by design; macOS 14
  to 25 (`wantsExtendedDynamicRangeContent`); a switch of the headroom while a frame shows; D1 on the new engine (the
  composited surface of a test pattern is byte-identical to prismarine1's with the headroom at 0); the rounds over a
  whole episode and their footprint against the hold's compaction.
- Not checked for 0036–0038: the build on the TV (its 120 Hz with variable refresh, scale 1.25, HDR on and off); HDR on
  through the subsurface after an SDR start and a switch while frames show, on an HDR output; X11 (the GL path's opaque
  texture and the frame mutex released before the draw); a compositor without `wp_fractional_scale_v1` or
  `wp_viewporter`; a move of the window between monitors of different scales; pointer, scroll and touch positions at a
  fractional scale by hand; the arm64 and debug builds run (built only); MAILBOX against FIFO for judder on a real
  output.
- Windows has not been played by hand. Under Windows on the workstation, runs over ssh in session 0 are offscreen.
  Frame pacing at 120 Hz on the TV, the HDR swapchain and its colour space, pads (SDL in session 0 sees none) and the
  window wait for the owner's desktop; `F:\mcsm\OWNER-README.txt` on that machine has one command for each.
- S2's whole season sliced under Windows with one impellerc process per logical processor is not measured.
- Microsoft Defender was the busiest process while the shaders bundled on Windows. An exclusion of the data folder
  needs an elevated PowerShell. It is the owner's choice (`F:\mcsm\OWNER-README.txt` on that machine) and a hint of the
  setup ([production spec](../superpowers/specs/2026-12-03-production-design.md) "Microsoft Defender"); its gain is not
  measured.
- One build under Windows on the workstation failed in the Flutter runner's C++ targets with C1083 (`ctype.h`,
  `assert.h` and `stddef.h` of the UCRT not found) while seven later builds, one from a clean tree, did not. The
  environment that prismarine gives flutter, a plain `flutter build windows` and an MSBuild 17 nested in a build hook
  were ruled out; the cause is unknown.
- Debug builds: a fetched release with its debug archive built and ran the player on the Mac. A debug player has not
  run on Linux or Windows yet.
