# render_proof

The SP2f render proof. It renders a converted mcsm slice (`.fscene` + GLB prefabs + PNG textures) with flutter_scene, poses characters from converted clips, frames the shot from a Telltale camera agent, saves a PNG and exits. It never shows a window. See `docs/reports/2026-10-10-sp2f-render-proof.md`.

## Build

The internal disk is full, and exFAT breaks codesign. So builds run in a copy on the APFS toolchain image:

```sh
export PATH=/Volumes/mcsm-toolchain/flutter/bin:$PATH PUB_CACHE=/Volumes/mcsm-toolchain/pub-cache
cd "$(apps/render_proof/tool/sync.sh)" && flutter test && flutter build macos --release
```

## Run

```sh
apps/render_proof/tool/render.sh 120 \
  --slice=/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse \
  --scene=adv_forestTreehouse --camera=cam_cutsceneChore \
  --pose=Jesse:animations/skM1_jesse/skM1_idle_jesseHoldSword.glb:1.0 \
  --out=/Volumes/external/mcsm-data/reports/2f/treehouse-jesse.png
```

| Flag | Meaning |
|---|---|
| `--pose` | Can repeat; the clip path is relative to the slice |
| `--size=WxH` | Output size; default 1920x1080 |
| `--frames=N` | Frames rendered before saving; default 8 |
| `--no-nearest` | Keep trilinear sampling |

| Exit code | Meaning |
|---|---|
| 0 | Done |
| 64 | Usage error |
| 1 | Any other error; one line names the missing file or agent |
| 124 | Timed out (from `render.sh`) |

Renders are game-derived: keep them on the external drive, never in the repo.
