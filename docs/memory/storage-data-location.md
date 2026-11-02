---
name: storage-data-location
description: Data lives in the repo's gitignored data/ (or wherever .env's MCSM_DATA points); local Flutter in data/flutter; builds in the data/work mirror; never hard-code /Volumes paths
type: project
---

As of 2026-10-14 (user: "copy everything we need to mcsm project folder itself", "just use local flutter", "stop hardcoding /Volumes/external in scripts. make an .env"):

- **Data root `MCSM_DATA`:** the environment, else `MCSM_DATA=` in `<repo>/.env` (gitignored; `.env.example` documents it), else `<repo>/data` (gitignored). Dart reads it with `package:mcsm_paths` (`mcsmData()`, `mcsmPath(...)`; slices by season with `convertedSlice('ep101', season: 's1')` / `convertedSlicesDir()`, default s1, since refactor1); shell scripts `source tools/toolchain/env.sh` (zsh) or load `.env` the POSIX way. `data/` holds the live slices (`converted/s1/slices/ep101`, `adv_forestTreehouse`), the capture references (`captures/m0b7`, `perfA-old`), runs, footage (`reference/`), the Lua oracle and unluac (`tools/`), the exe disassembly (`research/2026-10-10/anim-translation/full_text.asm`) and the research data tests read.
- **Toolchain:** Flutter 3.47.7 stable in `data/flutter` (`MCSM_FLUTTER` overrides; update with `data/flutter/bin/flutter upgrade`), pub cache `data/pub-cache`. Flutter apps build in the mirror `data/work/mcsm` (tools/toolchain/sync.sh strips `resolution: workspace` there); `apps/mcsm_player/tool/{play,run,profile}.sh` use it.
- **The external drive** (`/Volumes/external/mcsm-data`, exFAT) still holds the full history (research worktrees, every capture and profile, `ep101-old`, the old `toolchain.sparsebundle`). It is a backup now; leave the user's other files on it alone. The internal disk had ~82 GB free after the move.

**Why:** the internal disk has room again, the exFAT drive slowed loads, and hard-coded drive paths broke whenever data moved.

**How to apply:** never hard-code a data path; use `mcsmPath(...)` / `$MCSM_DATA`. Write new outputs (slices, captures, runs, profiles) under `MCSM_DATA`. Never commit anything under `data/` (game-derived). The slicer's default `--out` is `MCSM_DATA/converted/<season>`. Related: [[game-files-and-archives]], [[feedback-no-pkill]].

**Layout of data/work vs data/evidence (2026-11-01, the user: "seems in work there are too many 'not an agent dirs'").** `data/work/` holds only live worktrees (`src-<name>`), build mirrors (`mcsm-<name>`), the coordinator's folder, the landing worktree and the shared clones; `tools/toolchain/clean-work.sh` cleans those. Agents' evidence (side-by-sides, oracle frames, scripts, logs) lives in `data/evidence/<name>/`, which docs cite as `data/evidence/<name>/...`; the 44 older evidence folders were moved there and every doc link rewritten. Agents delete raw intermediates before handing back and keep what the docs cite.
