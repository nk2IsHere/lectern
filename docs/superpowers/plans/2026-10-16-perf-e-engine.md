# Performance E: a patched Flutter GPU — plan

Spec: `docs/superpowers/specs/2026-10-16-perf-e-engine-design.md`. Status 2026-10-16: **phase 1 done** (sources read, measured, designed). Phase 2 waits for the main session to free disk (≥ 25 GB free) and confirm.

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
