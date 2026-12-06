---
name: goals
description: Open goals for mcsm in the owner's order — production grade (Windows, docs and README, a setup GUI, self-contained releases with an updater, game folder migrations); then the engine (one set of shaders, one engine, S1's glow check); then performance (60 fps, audio pools); then mods (runtime mods, mods not compiled in, the choice flowchart, smooth transitions, Vibrant Visuals); the editor far off
type: project
---

# Goals

Open goals with where each stands, in the owner's order (2026-12-02): make the player production grade so others can test and ship it, then the engine, then performance, then mods (the choice flowchart among them). What is in flight right now is in [state.md](state.md).
Done goals leave this page: their results live in the area docs and their choices in [decisions.md](decisions.md).

## Production grade: before others can test and ship it

### Windows on real hardware

- The player run natively on Windows on the workstation's own hardware (the owner boots it into Windows), HDR on its TV included; until now Windows ran only in the build VM and on a low-end tablet.
- Status: the workstation under Windows builds the player natively and sliced S2's Ep201 to Ep205 from its installs (the season's folder not finished; the machine went back to Linux); Ep201's route replays offscreen in session 0 on the RTX with pictures that match the Mac's to the eye. Frame pacing on the TV, the HDR present, pads and the window wait for the owner's desktop (one command each in `F:\mcsm\OWNER-README.txt` there).

### Docs and README that show the game

- The documentation cleaned up and pruned (the hard limit may drop to 800 lines then) and a README that shows off both seasons and the menus: what mcsm is, screenshots of S1 and S2 in play and of the main menu, how to get a game from one's own installs (owner, 2026-12-02).
- Status: done. The docs are pruned, the README shows both seasons and the menus, and since release 0.1.0 (2026-12-04) its Getting started has a part for players (the latest release) and one for developers (from source).

### The player made production grade

- A proper name, title and description for the player.
- A setup app with a GUI for the first run: point it at one's Season One and Season Two installs, it slices and cooks them into the game folder with progress, checks and plain errors, so the first setup is easy (the `mcsm game` tools behind it).
- Self-contained releases of the player for macOS, Windows and Linux that one points at the installs and gets a game from, with an updater (the player and its engine, and the game folder remade or marked when a new version needs it).
- Status: built ([spec](../superpowers/specs/2026-12-03-production-design.md), [plan](../superpowers/specs/2026-12-03-production-plan.md)): the setup in the player (S1–S7), unluac's replacement, the release bundles (a universal `.dmg`, a Windows zip, a Linux AppImage and tarball) and the updater (a signed `release.json`, the daily check, Settings, Game's rows, `mcsm self-update` with Go Back, checked on macOS and Linux). Release 0.1.0 is a draft on GitHub with the macOS and Linux bundles (2026-12-04); its Windows zip waits for the workstation under Windows. Left: the owner's switch of the repository to public (U0, after the history's private material is dealt with), an update with migrations between two real releases (U4), the README's split for players (R3b) and the owner's fresh computer per OS (R4).

### Game folder migrations

- A player version whose slicer or cook output changes brings a player's existing game folder forward without slicing it all again: each overlay records the format it was made with (its provenance and a format version), a release names the migrations it needs (a recook of one record, a marked step, a remake of only what changed), and the updater runs them with progress, in place or by remaking an overlay beside the old one and swapping it in; a folder too old to migrate is remade from the installs (owner, 2026-12-02: worked out within the production work, before releases ship). The tools today (`game update`, `mark`, `take`, `remake`) are the start of it.
- When this and the items above are done, mcsm counts as production grade; the engine work comes next (owner, 2026-12-02).
- Status: M1–M5 done (2026-12-03): each overlay records its `format` and `compatible`, a registry of migrations that `game update` runs, refreshes of packed overlays in place, the slicer's commits a reminder, and the main menu greying an episode the player cannot play with what to do. A real recook, refresh or remake migration has run only on copies and in tests.

## The engine

### One set of shaders for both seasons

- S2's 68,865 precompiled permutations (186 effects × feature bits, 486 node-compiled materials) folded back into effects written once with their features as flags, proven against the translated permutations by differential tests; S1's hand-ported shaders become the S1 effect set of the same framework ([design](../superpowers/specs/2026-11-07-s2-native-graphics-design.md)).
- Graphics in standard, extensible formats (owner, 2026-11-04): glTF 2.0 meshes, scenes and materials (KHR extensions, one of ours for what has none: lightmaps, Enlighten, glow, the outline), standard images, readable GLSL effects; the exe's layouts stay the test oracle.
- Status: in progress ([design](../superpowers/specs/2026-12-03-one-shader-set-design.md), [plan](../superpowers/specs/2026-12-03-one-shader-set-plan.md)). On main: A1–A3 (the census, the cache of compiled entries, the season's numbers), B1–B3 (the standard surface, `MCSM_material`, one reader), C1–C3 (specialization constants in prismarine5, the effect tiers, post, particle and compute folded). On the long-lived branch `fix-shaders-next`, which holds every format change as one step from format 1 to 2 and lands with the one live migration at 0.2.0 (the owner, 2026-12-04): B4, C4, C5, D1 (S1's effects in the app), E1 (no slice holds a program) and E3 (the cost table, Ep205's switch holds on the RTX). Left: E2's full sweep, prepared in eight chunks on the Mac's GPU, then this goal moves into decisions.md.

### Conversion in minutes, not hours

- Converting the games takes hours: S1 about 5 min an episode, S2 25 to 70 min, nearly all of it compiling S2's
  shaders (about 30,000 programs an episode, most of them the same in every episode). Ways in: compile each program
  once for the season (shared by its episodes and the female overlays), compile only what an episode draws with the
  rest on first use, and the folding of the permutations above (the owner, 2026-12-03: engine work after the
  production work; meanwhile a season plays from its first converted episode).
- Status: done on the branch, measured in E3 (the one shader set design, "Costs"): an S2 episode's cook writes its library forms in 18 to 89 s on the Mac, the slice of Ep201 takes 751 s whole against main's 1,483 s, both cold. An S1 episode compiles nothing. It moves into decisions.md with the shader goal once E2's sweep has run.

### One engine for both seasons

- One runtime and one handling path for both seasons, S1's data (its UI included) converted to S2's formats where they differ.
- Status: in progress ([design](../superpowers/specs/2026-12-04-one-engine-design.md), [plan](../superpowers/specs/2026-12-04-one-engine-plan.md); the owner's three decisions in decisions.md "One engine"). Done: A1–A2, the census (B1), B2–B5 (GameApp.exe's eight shared bindings, key callbacks dropped with a re-added scene, three rules no S1 data reaches gone), C3 (one voice lookup). Left: C1 (S1's texture sidecars, after the shader set's look reads KTX2 directly), C2 (S1 without its four slicer switches, one S1 remake), E1–E2.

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

