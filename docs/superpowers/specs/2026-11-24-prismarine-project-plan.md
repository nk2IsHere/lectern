# mcsm as a prismarine project: the plan

Status: done (2026-11-29). Track A landed on 2026-11-24, track C on 2026-11-25 (the [one game folder](2026-11-25-game-tree.md)),
track B on 2026-11-29 (the [one builder](2026-11-24-one-builder.md)) and track D on 2026-11-29, when a fresh Linux
computer made S1 from the installs file for file as the Mac's. The corpus after the last landing: 32 runs the same
(main e9833020). The decisions were taken with the owner (2026-11-24); the coordinator did the work itself.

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
   replaces `fetch_engine.sh` and `fetch_engine.ps1`. The steps are in "A1 in detail" below.
2. **The player's scripts.** Each script becomes either a `prismarine run` call with arguments for the app or a Dart
   tool of the player: `d1_check`, the scene bench, the profile run and the sync. The Linux and Windows play scripts
   become `prismarine run` on those platforms. `universal_app.sh` becomes `prismarine build macos --universal`.
3. **The corpus on the workstation.** `corpus_ws.sh` becomes a Dart tool that the gate calls, with the container and the
   lock as today. Result (2026-11-24): `corpus_ws.dart` ships the tree and the pin and runs the corpus there itself;
   `corpus_remote` left prismarine, as no other app runs a corpus over ssh.
4. **Shared code.** Survey `mcsm_math` against `prismarine_math`, `mcsm_paths` against prismarine's data folder, and
   `tools/profiler` against prismarine's profiler. Code that is generic moves to prismarine. Code that holds the
   game's conventions, such as the Telltale frame, stays in mcsm. Result (2026-11-24): all three stay. `mcsm_math`
   reimplements the UCRT of Minecraft2.exe from the exe's own code, where `prismarine_math` gives the same bits on every
   platform. `mcsm_paths` holds mcsm's data layout, and `tools/profiler` holds the player's bench, profile run and GPU
   trace beside the launcher of prismarine's profiler.
5. **The pin.** `tools/toolchain/prismarine.sh` becomes `tools/pin.dart`, a script without package imports: pin,
   link, unlink, check and map. A `prismarine pin` command landed first and left again, as only mcsm pins prismarine by
   git; `corpus_ws.dart` ships the pin to the workstation.
6. **The oracle's scripts.** The Wine and VM scripts stay scripts and move into mcsm's private repository, beside the
   machine setup. The public tree keeps no oracle scripts.

What stays in mcsm: the readers, converters and slicer, and the game's runtime and look.

### A1 in detail

`tools/toolchain/env.sh` does three jobs today. It loads `.env` and sets mcsm's own variables, `MCSM_DATA` and
`MCSM_BACKGROUND`. It finds the Flutter SDK and the pub cache. It finds the patched engine, fetched or built, and
derives the flags of `flutter build` from it: `mcsm_engine_args`, `mcsm_engine_profile_args`, `mcsm_engine_desc` and
`PRISMARINE_IMPELLERC`. The second and third jobs are what `prismarine env` and `prismarine engine` do, with the same
search order for the SDK and the same engine locator.

Thirteen places source it: the private gates of mcsm, the play, profile, scene bench and D1 scripts of the player,
the Linux and Windows play scripts, `corpus_ws.sh`, `tools/profiler/observe.sh` and `tools/toolchain/sync.sh`. The
engine flags are read by the play, scene bench and profile scripts and by the gate. `corpus_ws.sh` needs only the
pub cache, which `prismarine.sh` uses to find the pinned checkout. A1 keeps every caller working and moves the
second and third jobs to prismarine. A2 then removes the callers themselves.

The `prismarine` command that mcsm calls is `PRISMARINE_COMMAND`, else the one on the `PATH`, else the command at
mcsm's pin through `dart run prismarine_cli:prismarine` in `tools/mcsm`, which depends on it. The command finds the
engine release of an app from the app's own package config, so a newer command still gives the engine of mcsm's pin.
The gates and the workstation have no prismarine checkout on their `PATH` and use the command at the pin. The player
gets a `prismarine.yaml` with nothing to cook, so the command finds it as an app.

Steps, each landing through the gates:

1. **prismarine, `env --app`.** `prismarine env --app=<folder>` prints the lines for the engine release of that app,
   the `engine` of its `prismarine.yaml`. Without an app it keeps the release of its own checkout, as now.
2. **prismarine, profile builds.** `prismarine build --profile` builds on the profile out folder of the patched
   engine, which `prismarine engine build --mode=profile` makes. `prismarine env` also prints the flags of that out
   folder, as `PRISMARINE_ENGINE_PROFILE_ARGS`, when it exists. `prismarine doctor` lists it as optional.
3. **mcsm, `env.sh` on prismarine.** `env.sh` runs `prismarine env --app=apps/mcsm_player` and derives its old
   variables from the lines it prints: `mcsm_engine_args` from `PRISMARINE_ENGINE_ARGS`, `mcsm_engine_profile_args`
   from `PRISMARINE_ENGINE_PROFILE_ARGS` and `mcsm_engine_desc` from the engine folder. Its own engine search, the
   check of the fetched release and the fallbacks to `data/flutter` and `data/pub-cache` go. It stops with the fix
   when no `prismarine` command is on the `PATH`. `MCSM_LOCAL_ENGINE=off` keeps its meaning, the stock engine.
4. **mcsm, the engine fetch.** `fetch_engine.sh` and `fetch_engine.ps1` go. The README, `engine.md`, `.env.example`
   and the machine notes give `prismarine engine --app=apps/mcsm_player`.
5. **The private gates.** They source `env.sh` as before and so take the toolchain from the command at the pin. They
   change only when A2 removes `env.sh`.

Checks: the gate and D1 at each mcsm step. The picture cannot change, so D1 must stay byte-identical. The workstation
runs `prismarine env --app` and the start of the corpus container once, without a corpus run. The engine chosen by
the new `env.sh` is compared with the old one's on the Mac and on the workstation, before the old search goes.

Status: landed 2026-11-24 (prismarine a54fd7b, mcsm ebd940eb). The new `env.sh` sets every variable exactly as the
old one on the Mac, through the command at the pin as the gates run it. The same landings made `prismarine.yaml` the
source of truth and moved the naming and the publish of engine releases into prismarine's private repository.

After A1, `env.sh` holds only mcsm's own variables and the old names for the A2 callers. A2 removes it with the last
caller. `corpus_ws.sh` also calls `corpus_remote.sh` of `prismarine_replay`, a shell script in prismarine, which goes
when A3 makes the corpus a Dart tool.

### A2 in detail

Each script of the player and its tools gets one replacement. The defaults that the scripts pass, such as the ep101
slice of `play.sh`, move into the player's own defaults, so a bare `prismarine run` starts the game as `play.sh` does.

| Script | Replacement |
|---|---|
| `tool/play.sh` | `prismarine run --app=apps/mcsm_player`, attended. Its arguments follow `--` |
| `tool/linux/play.sh` with its Dockerfile, `tool/windows/play.ps1` | `prismarine run` on Linux and on Windows |
| `tool/run.sh` | `prismarine run --no-build --timeout=<s>`, two options of the command for any app: run the built app, and stop it after a time with exit code 124 |
| `tool/profile.sh` | `prismarine run --profile -- --profile=<dir>`, with `PROFILE_WINDOWS` as now |
| `tool/scene_bench.sh` | `tools/profiler/bin/scene_bench.dart` alone, which builds through `prismarine build` |
| `tool/d1_check.sh` | `apps/mcsm_player/tool/d1_check.dart` with `make` and `compare`, which the gate calls |
| `tool/universal_app.sh` | `prismarine build macos --universal` |
| `tool/build_shadow.sh` | a Dart tool of `apps/mcsm_shadow` |
| `tool/sync.sh`, `tools/toolchain/sync.sh` | none, when the player builds in place (below) |
| `tools/profiler/observe.sh`, `gpu_trace.sh` | Dart tools in `tools/profiler`. prismarine's own `observe.sh` becomes a Dart tool of its profiler too |
| `tools/toolchain/clean-work.sh` | the private repository, as it handles the coordinator's folders |
| `tools/toolchain/env.sh` | removed with its last caller |

The build mirrors exist because Flutter builds once failed inside the pub workspace. prismarine's sample builds in
place inside its workspace, so A2 first builds the player in place in a worktree and compares the app with a mirror
build. When the two apps are equal, the mirrors and both `sync.sh` go, and the gates build in the land tree.

Checks: the gate and D1 for each step. The replaced script and its replacement run the same case once before the
script goes: the same D1 frames, the same profile windows and the same bench rows.

Status: landed 2026-11-24 (mcsm 3eb06ce7, prismarine 27e6f9d). The player builds in place and gives the mirror's D1, and
the gate's Flutter side runs in the land tree. `prismarine run --app=apps/mcsm_player` replaces the play scripts of
macOS, Linux and Windows, with Episode 1 and the repository's routes by default and the snapshot shadow as the player's
asset step. Dart tools replace the rest: `d1_check.dart`, `scene_bench.dart`, `profile_player.dart`, `gpu_trace.dart`
and prismarine's `observe.dart`. `clean-work.sh` is in the private repository. A Linux build through the command passed
in the workstation's container; the Windows build is not run yet. The GPU trace's naming of frames names none of the
current runner's traces and needs redoing.

Status of A3 to A6: landed 2026-11-24 (mcsm 18948ddb for A6; A3, A4 and A5 with prismarine 29cb086). `env.sh` and
`tools/toolchain` are gone: the gate takes the toolchain from `prismarine env --app=apps/mcsm_player`. The Lua
fixtures build through `packages/mcsm_lua/tool/fixtures.dart`. Track A is done.

## Track B, one renderer and S1's cook

1. **Survey.** List every difference between the two builders for D1's frames and the heavy scenes of both seasons:
   passes, draws, kept draws, rows, skinning, targets, shadows, post, particles, text and UI. Each difference gets
   one of three verdicts: the same function in two forms, a season's own procedure, or a gap of one season. The
   result goes in `research/2026-11-24/merge/` and fixes the shape of the shared builder.
2. **S1's cook.** `mcsm cook` gives S1 slices what S2 slices have: geometry pools and texture arrays through
   `prismarine_assets`, material records from S1's keys, and S1's programs in the effect form with pulled vertices.
   S1 then draws its pulled passes from `cooked/`, as S2 does. The slice keeps its glTF and PNG files as the editable
   source. Then the plain path goes (owner, 2026-11-26): its builder, its programs (`cooked/shaders` of S1's
   episodes, today identical in all of them) and its fallbacks; both seasons draw pulled. S1's pulled data is in the
   game folder (2026-11-26: arrays as stored, pools gzipped: Ep101's 3.7 GB to 0.8 GB) and every pass that draws its meshes
   pulls (main, occlusion, shadow maps, glow mask, the UI scenes' and render textures' views, the depth of field's
   linear depth; D1 taken again for 10 invisible pixels of the glow mask). The plain packing and S1's plain mesh
   programs went on 2026-11-29 (cbcbc6a8; the one-builder spec, D1).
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
2. **One game folder.** Both seasons sit in one folder of plain, editable files, each season and each episode an
   overlay side by side; a season holds each path once and an episode what differs from its season, as the owner
   laid it out (2026-11-25: one folder to manage, no content store). Mods are overlays on an episode or a season.
3. **Stamps.** Each episode names the commit whose slicer made it; a slicer change since makes it stale, which is what
   track D's refresh reads.
4. **The slicer and the refresh tools write into the folder.** A slice or a refresh writes into a staging slice or an
   episode's copy, and `mcsm game take` puts it in the episode's place.
5. **The player reads the folder.** The per-episode slices are retired once the folder is checked: every file of
   every slice reads through the lookup as the same bytes, D1 and the data tests pass. No `.prev` copy is kept.

Status (2026-11-25): C1 is done ([survey](../../../research/2026-11-25/store/survey.md): 81.7 GB of slices hold
56.0 GB of distinct content, the seasons share almost nothing, and 23,068 paths differ by episode). C2 to C5 follow
the [one game folder's spec](2026-11-25-game-tree.md): `converted/game/` holds S1 in 14.6 GB of season and 2.5 GB of
episodes, the lookup in `mcsm_paths` serves every reader, and `mcsm game` builds, checks, copies, takes and remakes.
A content store came first and was dropped as too much machinery for one folder a person manages.

## Before track D: the manifest

The owner asked for it (2026-11-25): what `manifest.json` holds, what has to stay and what can be derived or go,
key by key, in the [one game folder's spec](2026-11-25-game-tree.md) "What manifest.json holds". The cook takes what
the folder's files can give (the agents, scenes, names and symbols), so that an edit of a record takes effect; the
manifest keeps what only the install knows. Decided with the owner before track D starts.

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

Track A first, as every later step builds and runs through the command. Then B, as the merge settles the cooked
formats that C stores. Then C, then D. One corpus run follows the last landing.

## Decisions (owner, 2026-11-24)

1. One game tree holds both seasons.
2. One command does everything: `prismarine run` slices, cooks, builds and runs, and refreshes the parts of the tree
   that a slicer change made stale. A GUI with a good UX comes later.
3. R1 is part of track B.
4. The oracle's scripts stay scripts and move into the private repository.
5. `prismarine.yaml` is the source of truth of a project: the engine release, the Flutter version, the shaders and the
   asset steps. The command checks the release against the prismarine that the app resolves. The player's
   `prismarine.yaml` names its release and Flutter version from A1 on.
6. The `prismarine` command takes only what any prismarine app needs. mcsm's own plumbing, the pin and the corpus on
   the workstation, stays in mcsm. Each new command is decided case by case.
