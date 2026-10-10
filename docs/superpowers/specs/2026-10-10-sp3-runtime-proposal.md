# Sub-project 3 (runtime core): decisions proposal

**Status:** answered on 2026-10-10 (`docs/memory/decision-sp3-runtime.md`):
- D1 = A;
- D2 = B;
- D4 visual = public footage;
- D4 audio = a CrossOver bottle (the user has CrossOver) running the game's own FMOD 1.06 DLLs.

The remaining decisions are executor rulings under the standing autonomy (`docs/memory/feedback-autonomy.md`).

**Inputs:**
- Research, saved in the repo:
  - `research/2026-10-10/sp3/REPORT-chores.md`: chore playback traced in `GameApp.exe`;
  - `REPORT-look.md`: the S1 D3D9 shading model, rebuilt from the shader packs;
  - `REPORT-audio.md`: audio, lip sync, the event census and backends;
  - `REPORT-scenario.md`: what the treehouse opening actually runs.
- The SP2 outputs (`docs/memory/status-sp2*.md`).

## What we now know (short)

- **Chores** are simpler at runtime than in the file.
  - Each resource's `Time` curve maps chore time to resource time; blocks are only editor metadata.
  - `contribution` and `additive` curves drive a per-agent priority mixer, and bone-group masks select bones.
  - When a chore ends it releases its pose, unless end-pause is set.
  - Joint 0 comes from the pose layer.
  - Every rule here is traced to an exe address.
- **The look** is D3D9 SM3 with no toon lighting. Its parts:
  - lightmaps in gamma space;
  - at most 4 lights per object, with wrap lighting and light groups;
  - SH probes on characters;
  - linear fog on view depth;
  - screen-space shadows;
  - inverted-hull outlines on a few mobs;
  - a camera-relative "light composer" rig for characters.

  A throwaway flutter_scene proof with custom `.fmat` materials already looks like the game: a warm lightmapped interior, lavender fog, and characters lit by their own group.
- **Lip sync** = a per-line string track ("Speaker - Mouth Shape") that switches mouth *meshes*, via the rule in `Mouth.lua`. There are no bones or phonemes. Eyes, blinks and moods are skeletal clips.
- **Audio:**
  - All the slice's audio is 2D. Voice timing comes from the chore.
  - The slice triggers 151 FMOD events: 121 in `Common.bank`, which the slice doesn't carry yet.
  - The mix needs sends, sidechain ducking (dialog ducks music and SFX), snapshots, EQ, lowpass, a compressor, a limiter and reverb.
  - flutter_scene's audio contract can't express these. `flutter_soloud` can play sample-accurately but has no sends or sidechain.
- **The opening:**
  1. Episode boot runs the prologue `TheEnd`.
  2. Its dialog ends by loading `ForestTreehouse`.
  3. The treehouse runs `env_forestTreehouse.dlog` from `cs_treeHouse`: an idle "blocker" chore, a 13.45 s performance chore, then the first choice (3 options plus a timeout default).
  4. Meanwhile an "Idle" exchange (7 s) sets the choice timer.

## D0. Prerequisite fixes (executor; done before SP3 relies on the data)

1. **Episode-scoped mounting.** The engine boots one episode:
   - the constant sets, plus `MinecraftNNN`, plus the episode's `SubProject - Resource Sets` (UI, Menu);
   - plus the localization sets that scripts enable (Jesse's voice gender, language).

   Our VFS mounts every episode and takes the global winner. That gives 957 of the slice's 2,742 files from the wrong archive (561 differ, e.g. `skM1_jesse.prop`), and it would break Ep101's own entry (`env_theEnd.dlog`). The fix:
   - add an episode profile to the `telltale` VFS;
   - add `mcsm slice --episode 101`, defaulting to male Jesse and English;
   - re-slice the treehouse;
   - re-check every report number that depends on the data.
2. **Converter gaps the runtime needs:**
   - `Common.bank` and `Common Streaming` in the slice;
   - in `events.json`: effect parameters (PMEF), parameter → DSP/send routes and snapshot entries;
   - `.ambience` records and `_Project.soundeventbankmap`;
   - `.style` StyleGuide records (they're off in the treehouse, so record-only);
   - a `.probe` (LightProbeData) reader, which currently fails;
   - the `_TOON_NORMAL` attribute in a form flutter_scene keeps;
   - resolved key names into `narrative.md`.

## D1. SP3's end-to-end target (you)

| Option | What plays | Driver |
|---|---|---|
| **A (recommended)** | From scene open through the first choice's timeout branch, about 50 s of continuous cutscene: the blocker idle → `cs_treeHouse_1` (camera cuts, lens, visibility, Olivia's line with voice and lip sync, SFX, music, ambience, reverb) → the 7 s idle exchange with its timer → the default choice → `cs_treeHouse_5` → `cs_treeHouse_7` | A hand-written Dart step list standing in for SP4's flow format, using only the runtime API |
| B | Only `cs_treeHouse_1` (13.45 s) | Trivial |
| C | A + all three treehouse choices with a minimal on-screen choice picker | Same, plus a crude input UI, which is SP5's job |

**Deliverable:**
- a desktop app that plays the target in real time with sound;
- an offscreen frame sequence plus a timestamped event log, checked against the chore data. For example: the cut to `cam_olivia_OTS` at 8.266 s, Olivia's line at 6.03 s, and Reuben hidden at 9.061 s.

## D2. Look (you)

| Option | What | Cost | Fidelity |
|---|---|---|---|
| **B (recommended)** | A Telltale effect model as custom `.fmat` materials, with per-object light selection on the CPU, following the traced shaders. Shading families: lightmap, lit with SH, alpha test, emissive, gamma-space output and depth fog. Runtime: light groups, the light-composer rig, probe SH, and later shadows, outlines and post | Medium | High; every formula traces to a shader program |
| A | flutter_scene's PBR with mapped lights and engine fog | Low | Low–medium: wrong colour space, falloff and fog; no wrap; IBL specular |

Within B, the order would be:
1. lightmap/lit/fog/groups/SH/composer;
2. shadows;
3. outlines (only the pig, creeper and stone in the treehouse);
4. post (identity in the treehouse).

## D3. Audio engine (executor, unless overruled)

Our own **pure-Dart event player and mixer** (`packages/mcsm_audio`), continuing D5 = A:
- **Mixing:** a deterministic 48 kHz float graph built from the bank model (sends, sidechain compressors, snapshots, EQ/lowpass/pan/limiter/reverb DSPs), with offline `renderToWav` for golden tests.
- **Output:** `flutter_soloud` (MIT/zlib) used only as the PCM sink.
- **Clock:** the chore and lip-sync clock runs off rendered samples minus output latency.
- **Decoders:** MP3/Vorbis sit behind an interface. The first implementation uses the public-domain C decoders (minimp3, stb_vorbis) through Dart build hooks, which desktop-first allows; pure Dart can come later.
- **Spike first:** the first task proves underruns, latency and CPU on macOS before the rest is built.

## D4. Reference oracles (you)

The look and the mix maths each rest on a few inferred constants: gamma vs linear, exposure, the light-selection rule, and FMOD's DSP and snapshot maths. These sources would let us check against the original:
- **Visual:** reference frames of the treehouse opening from the original game.
  - Option (a): you capture them on a Windows machine.
  - Option (b): we use frames from public playthrough footage as a visual reference only; nothing is stored in the repo.
  - Option (c): none, and we rely on the traced data.
- **Audio:**
  - Option (a): an fmod.com account plus the FMOD EULA, to use FMOD 2.03 as a dev-time renderer of the original banks. Nothing is shipped.
  - Option (b): Wine running the game's own FMOD 1.06 DLLs.
  - Option (c): none.

## D5. Lip sync and faces (executor)

- **Lip sync:** reimplement `Mouth.lua`'s rule in Dart: the mouth-shape property selects one visible `…_mouth<Shape>` mesh. If SP4 decides to run the original Lua, it can swap our version for the script.
- **Eyes, blinks and moods** play as ordinary clips through the chore mixer.

## D6. Package layout (executor)

| Package | Contents | Flutter? |
|---|---|---|
| `packages/mcsm_chore` | chore engine: controllers, curves, mixers, property tracks, agent remap | pure Dart, unit-tested against chore JSON |
| `packages/mcsm_audio` | D3 | pure Dart core + output adapter |
| `packages/mcsm_look` | `.fmat` materials and light selection | Flutter |
| `apps/mcsm_player` | the scene host: loads a slice, binds the chore engine to flutter_scene nodes, runs the D1 driver | Flutter |

The render proof stays as a regression tool.
