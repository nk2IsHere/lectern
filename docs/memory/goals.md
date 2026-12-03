---
name: goals
description: Open goals for mcsm in the owner's order — archives and schedules in flight; then production grade (tests without private data, Windows, female overlays, docs and README, a setup GUI, self-contained releases with an updater, game folder migrations); then the engine (one set of shaders, one engine, S1's glow check); then performance (60 fps, audio pools); then mods (runtime mods, mods not compiled in, the choice flowchart, smooth transitions, Vibrant Visuals); the editor far off
type: project
---

# Goals

Open goals with where each stands, in the owner's order (2026-12-02): finish what is in flight, then make the player production grade so others can test and ship it, then the engine, then performance, then mods (the choice flowchart among them). What is in flight right now is in [state.md](state.md).
Done goals leave this page: their results live in the area docs and their choices in [decisions.md](decisions.md).

## In flight

### Overlays packed into archives

- Each overlay packed into its data archive and `cooked.zip` beside its `metadata.yml`, archives the default form, loose files over them, the folder form kept for development and mods (owner, 2026-12-01 and 02; [spec](../superpowers/specs/2026-12-02-overlay-archives-design.md), [plan](../superpowers/specs/2026-12-02-overlay-archives-plan.md)).
- Status: A1–A7 done (the archive library, every reader, `pack`/`unpack`/`mark`, the slicer and cook writing either form, S2 sliced into archives, measured). Cold reads on the workstation's spinning disk are much faster packed (Ep201's recap 16.7 → 9.8 s); warm holds are slower, and that is being fixed before the live folders are packed (A8) and the corpus runs (A9).

### Schedules for both seasons

- S1's preload schedules, empty today because S1's data has no preload packages, derived from the flows, scenes and dialogs and checked against recorded runs; the same derivation fills what S2's packages miss (owner, 2026-12-02). Feeds streaming's read-ahead and the archives' order.
- Status: in progress (an agent derives S1's schedules from the flows, scenes and dialogs and fills S2's gaps the same way, checking coverage and holds on recorded runs).

## Production grade: before others can test and ship it

### Tests without private data

- No test reads our private evidence; oracle expectations are committed fixtures of measured numbers; tests that need game data read the player's own installs and skip cleanly without them ([testing](../areas/testing.md) "Test data"; owner, 2026-12-02: tests on non-public data mean only we can test and release).
- Status: the rule and three tests done; still reading private data: the two preshader tests, the Enlighten crate's oracle tests, and 12 tests that read `$MCSM_DATA/research` or `reference` (listed in testing.md's open items).

### Windows on real hardware

- The player run natively on Windows on the workstation's own hardware (the owner boots it into Windows), HDR on its TV included; until now Windows ran only in the build VM and on a low-end tablet.
- Status: the workstation under Windows builds the player natively and sliced S2's Ep201 to Ep205 from its installs (the season's folder not finished; the machine went back to Linux); Ep201's route replays offscreen in session 0 on the RTX with pictures that match the Mac's to the eye. Frame pacing on the TV, the HDR present, pads and the window wait for the owner's desktop (one command each in `F:\mcsm\OWNER-README.txt` there).

### Female Jesse in every episode

- A female overlay (`ep<n>_female`) sliced for every episode, so every Jesse the menu offers plays; the setup makes them by default (`mcsm game update`, `--no-female` leaves them out).
- Status: all thirteen made on the Mac and checked (`mcsm game check` and a new game each), 0.34–0.51 GB packed in S1 and 0.86–1.47 GB in S2 (8.9 GB in all), in a staging folder (`data/work/female-data`) whose `take.sh` puts them into the live folder ([pipeline](../areas/pipeline.md) "The game folder").

### Docs and README that show the game

- The documentation cleaned up and pruned (the hard limit may drop to 800 lines then) and a README that shows off both seasons and the menus: what mcsm is, screenshots of S1 and S2 in play and of the main menu, how to get a game from one's own installs (owner, 2026-12-02).
- Status: not started.

### The player made production grade

- A proper name, title and description for the player.
- A setup app with a GUI for the first run: point it at one's Season One and Season Two installs, it slices and cooks them into the game folder with progress, checks and plain errors, so the first setup is easy (the `mcsm game` tools behind it).
- Self-contained releases of the player for macOS, Windows and Linux that one points at the installs and gets a game from, with an updater (the player and its engine, and the game folder remade or marked when a new version needs it).
- Status: not started. The main menu is the in-app launcher and `prismarine build` makes the player; there is no setup app, no release packaging and no updater.

### Game folder migrations

- A player version whose slicer or cook output changes brings a player's existing game folder forward without slicing it all again: each overlay records the format it was made with (its provenance and a format version), a release names the migrations it needs (a recook of one record, a marked step, a remake of only what changed), and the updater runs them with progress, in place or by remaking an overlay beside the old one and swapping it in; a folder too old to migrate is remade from the installs (owner, 2026-12-02: worked out within the production work, before releases ship). The tools today (`game update`, `mark`, `take`, `remake`) are the start of it.
- When this and the items above are done, mcsm counts as production grade; the engine work comes next (owner, 2026-12-02).
- Status: not started as such; its pieces exist: each overlay's provenance, `game update --check` (staleness by the slicer's commits), `game mark`, `take` and `remake`; overlays record no format version yet.

## The engine

### One set of shaders for both seasons

- S2's 68,865 precompiled permutations (186 effects × feature bits, 486 node-compiled materials) folded back into effects written once with their features as flags, proven against the translated permutations by differential tests; S1's hand-ported shaders become the S1 effect set of the same framework ([design](../superpowers/specs/2026-11-07-s2-native-graphics-design.md)).
- Graphics in standard, extensible formats (owner, 2026-11-04): glTF 2.0 meshes, scenes and materials (KHR extensions, one of ours for what has none: lightmaps, Enlighten, glow, the outline), standard images, readable GLSL effects; the exe's layouts stay the test oracle.
- Status: one renderer and builder for both seasons is done (2026-11-29); the permutations are not folded yet.

### One engine for both seasons

- One runtime and one handling path for both seasons, S1's data (its UI included) converted to S2's formats where they differ.
- Status: the renderer is shared; the runtime and the data are not.

### S1's glow-max check

- `LookPasses` looks for S1's programs in a path that does not exist, so S1's glow-max check has always been off; fixing it may change S1's glow frames, so it is checked against the exe first.
- Status: found (2026-12-02), not checked against the exe.

## Performance

### 60 fps

- Every scene of every episode holds frame time ≤ 16.7 ms at p99 and max on the reference Mac (M2 Pro), measured per scene on a quiet machine; memory bounded through a whole episode with no growth per scene change, well below swapping; the same on the workstation's RTX at 4K.
- Performance work reads what the AOT compiler produces for hot paths and reports bytes allocated per frame and GC time; structural fixes, frames byte-identical.
- Status: not reached. The Mac's switch holds are about 1–1.5 s (mostly the open's own sim ticks), its footprint 4.8–5 GB median; at 4K on the RTX the menu holds 59 frames a second and Ep201's 3D pictures about 54 a second, with the UI isolate, the workers and the GPU next ([perf](../areas/perf.md)). A fresh per-scene measurement on a quiet machine comes first.

### Audio pools

- A slice's sounds cooked into pools, so a scene's audio loads in a few large reads.
- Status: not started.

## Mods

### A choice flowchart per episode (a mod)

- In the style of Detroit: Become Human's (owner, 2026-11-20; a mod, owner 2026-12-02): the choices taken, the branches they open and the scene and cutscene variants each leads to, drawn from the branch tables each episode's bring-up records. The rest of the Flutter UI is done (menus, in-play screens, pads, developer options; [player](../areas/player.md)).
- Status: not started; each episode's branch tables exist (`cooked/branches.json`).

### Mods with screens and logic

- Runtime mods as decided (decisions.md "Code in mods, two tiers"): a mod's Lua over PrismUI and the game's API, its screens as `rfw` files bound to the UI model, its assets and precompiled shader bundles as overlay files, all working in the shipped app.
- Status: designed (decisions.md "Code in mods, two tiers"), not built; only the build-time tier exists (`mods/ui`, `mods/hdr`).

### Mods not compiled into the player

- Build-time mods (today `mods/ui` and `mods/hdr`) are Dart packages compiled into the player and registered when it starts: every build carries every such mod's code, and adding or removing one means building the player again; the game folder's pointer only turns a compiled-in mod on or off (owner, 2026-12-02: "definitely a problem", no good solution known yet). Later, designed through brainstorm → spec; candidates then: more of a mod's work in the runtime tier, a mod compiled against a stable player API and loaded as its own isolate group, a plugin boundary in prismarine.
- Status: not started; no approach chosen.

### Smooth transitions (a mod)

- An opt-in mod that eases the shipped game's snaps at cuts and chore hand-overs at presentation only (the sim stays exact), designed when mod work starts.
- Status: not started.

### A Vibrant Visuals look (a mod)

- An opt-in look modelled on Minecraft's [Vibrant Visuals](https://minecraft.wiki/w/Vibrant_Visuals) (owner, 2026-11-04): physically based materials, sun and moon light with shadows, volumetric fog and light shafts, water reflections, emissive blocks as lights, bloom and grading; another effect set over the same glTF scenes, the faithful look the default.
- Status: not started.

## Far future

### Editor

- An editor for chores and gameplay with good UX; every format readable, editable and writable back; all assets editable, Enlighten's data included (owner, 2026-11-07); edited Lua checked for equivalence with differential traces against the original.
- Status: not started.

