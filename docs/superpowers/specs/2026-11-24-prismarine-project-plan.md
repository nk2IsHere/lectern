# mcsm as a prismarine project: the plan

Status: plan, decisions taken with the owner (2026-11-24). The coordinator does the work itself, without agents.

The work has four tracks: the toolkit, the renderer merge with S1's cook, the slices merge with dedup, and the player as
a prismarine app. Each track ends in a state that lands through the gates on its own. The corpus runs once, after the
last track.

## Where mcsm is now

- **Rendering.** Both seasons draw through prismarine's runner and frame plans, on the build isolate, since the merge
  of 2026-11-12 (M0 to M4). Two frame builders remain: S1's (`tt_*`, 5,082 lines in 15 files) and S2's (16,008 lines
  in 52 files), with two shadow systems, two post chains and two sets of programs. S1's programs keep the old look's
  material form.
- **Cooking.** An S2 slice cooks per-scene geometry pools, texture arrays and pulled programs into `cooked/`. An S1
  slice cooks only its programs and draws its glTF meshes and PNG textures as they are.
- **Slices.** One slice per episode. S1's eight take 17.4 GB and S2's five take 52.1 GB. Files with the same path and
  size in two or more episodes add up to 3.4 GB of S1 (19 %) and 12.5 GB of S2 (24 %). The largest shares are S2's
  textures (4.6 GB), json (1.9 GB) and audio (1.5 GB) and S1's animations (1.0 GB) and audio (0.8 GB). This is a lower
  bound: the same content under another name is not counted.
- **Toolkit.** mcsm keeps its own `env.sh`, engine fetch, `prismarine.sh` for the pin, player scripts (run, play,
  profile, scene bench, universal app, sync, the Linux and Windows play scripts), `d1_check.sh`, `corpus_ws.sh`, a
  profiler folder and `mcsm cook`. Its lint already runs prismarine's. The oracle's Wine and VM scripts are specific to
  the game's exes.

## Track A, the toolkit on prismarine

Small steps, each one landing on its own. They come first, so every later track builds, cooks and runs through the
`prismarine` command.

1. **Toolchain.** `prismarine env` replaces `env.sh` for the Flutter SDK, the pub cache and the engine. mcsm keeps only
   its own variables (`MCSM_DATA`, the installs) in a small file that the private setup reads. `prismarine engine`
   replaces `fetch_engine.sh` and `fetch_engine.ps1`. The `MCSM_IMPELLERC` rename is the first step of this and is in
   flight now.
2. **The player's scripts.** Each script becomes either a `prismarine run` call with arguments for the app or a Dart
   tool of the player: `d1_check`, the scene bench, the profile run and the sync. The Linux and Windows play scripts
   become `prismarine run` on those platforms. `universal_app.sh` becomes `prismarine build macos --universal`.
3. **The corpus on the workstation.** `corpus_ws.sh` becomes a Dart tool that the gate calls, with the container and the
   lock as today.
4. **Shared code.** Survey `mcsm_math` against `prismarine_math`, `mcsm_paths` against prismarine's data folder, and
   `tools/profiler` against prismarine's profiler. Code that is generic moves to prismarine. Code that holds the
   game's conventions, such as the Telltale frame, stays in mcsm.
5. **The pin.** `tools/toolchain/prismarine.sh` becomes a `prismarine` command for apps that use prismarine as a git
   dependency: pin, link, unlink and check.

6. **The oracle's scripts.** The Wine and VM scripts stay scripts and move into mcsm's private repository, beside the
   machine setup. The public tree keeps no oracle scripts.

What stays in mcsm: the readers, converters and slicer, and the game's runtime and look.

## Track B, one renderer and S1's cook

1. **Survey.** List every difference between the two builders for D1's frames and the heavy scenes of both seasons:
   passes, draws, kept draws, rows, skinning, targets, shadows, post, particles, text and UI. Each difference gets
   one of three verdicts: the same function in two forms, a season's own procedure, or a gap of one season. The
   result goes in `research/2026-11-24/merge/` and fixes the shape of the shared builder.
2. **S1's cook.** `mcsm cook` gives S1 slices what S2 slices have: geometry pools and texture arrays through
   `prismarine_assets`, material records from S1's keys, and S1's programs in the effect form with pulled vertices.
   S1 then draws its pulled passes from `cooked/`, as S2 does. The slice keeps its glTF and PNG files as the editable
   source.
3. **One builder.** The shared builder holds kept draws, rows, mesh resources, skinning, targets, UI, text and
   particles. Each season keeps a pass list and the constants of its own exe. The survey's "same function in two
   forms" items fold into one. The shadow systems and post chains stay per season where the exes differ, as passes of
   the shared builder.
4. **R1, materials as data.** S2's Mesh becomes one program per lighting key with its materials as data, as S1's
   surfaces are after step 2. Both seasons then share one material model and one lit-geometry path. The translated
   programs stay the test oracle for the picture.
5. **Generic parts to prismarine.** Parts of the shared builder that are not the game's, such as kept draws, rows,
   skinning batches and the target allocation, move into prismarine's frame and render packages next to
   `prismarine_pbr`.

Checks for each step: D1 byte-identical where the arithmetic is unchanged, S2's replayed plans equal, and capture sets
old against new on Metal and on Vulkan. Where pulled vertices move bits in S1's frames, D1 is taken again once, as
stated in the landing.

## Track C, one game tree for both seasons

1. **Survey.** Hash every file of the live slices to get the real dedup, as the path and size count above is a lower
   bound. Decide case by case what a slice holds where, by consistency and the player's experience. Cook the branch
   tables of every episode, S1's included, beside the game tree. Plan the audio pools.
2. **The store.** One game tree holds both seasons and each asset once: meshes, textures, clips, sounds and programs.
   Each episode keeps its manifest, boot, resource sets and scenes, which point into the store. The cooked cache is
   shared the same way.
3. **Parts with stamps.** Each part of the tree carries a stamp of the slicer code and the install files that made it,
   as the cook's outputs do. A slicer change then makes only the parts it touches stale. This makes the refresh of
   track D cheap.
4. **The slicer writes into the store.** Slicing an episode adds only content that the store lacks. The refresh tools
   (`effects_refresh`, `programs_refresh`, the targeted refreshes) work on the store.
5. **The player reads the store.** The per-episode slices are retired once the store is checked: every episode's
   manifest resolves the same bytes, D1 and the episode checks pass. No `.prev` copy is kept.

## Track D, the player as a prismarine app

After tracks B and C, the player gets a `prismarine.yaml`, and one command does everything. Its asset steps make the
game tree from the installs and cook it. On a fresh computer that has the installs, `prismarine run
--app=apps/mcsm_player` slices, cooks, builds and starts the game. For a developer, the same command refreshes the
parts of the tree that a slicer change made stale, then cooks and runs. `prismarine doctor` checks the installs too.
The gates call the `prismarine` command for every build.

The asset steps of prismarine gain what this needs: a step made of parts with their own stamps, progress lines for a
step that runs for hours, and a step that can be stopped and resumed. A GUI for the command comes later, with the
launcher of the production goals.

## Order

A1 and A2 first, as they are small and every later step uses them. Then B, as the merge settles the cooked formats
that C stores. Then C, then D, then the rest of A. One corpus run follows the last landing.

## Decisions (owner, 2026-11-24)

1. One game tree holds both seasons.
2. One command does everything: `prismarine run` slices, cooks, builds and runs, and refreshes the parts of the tree
   that a slicer change made stale. A GUI with a good UX comes later.
3. R1 is part of track B.
4. The oracle's scripts stay scripts and move into the private repository.
