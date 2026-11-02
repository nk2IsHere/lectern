# S2 roadmap — approved 2026-11-02

Status: **approved by the user on 2026-11-02** ("Approve, go ahead"; decisions below), written by the coordinator from the S2 survey (`research/2026-11-02/s2survey/REPORT.md`, [status-s2-survey](../../memory/status-s2-survey.md)). Decisions are recorded in [decision-s2-roadmap](../../memory/decision-s2-roadmap.md).

## Goal

Port Minecraft: Story Mode Season 2 (Ep201–205) to the same engine with the same fidelity rule as S1: the shipped game's behaviour, checked against the real exe. Then one engine for both seasons ([goal-unified-engine](../../memory/goal-unified-engine.md)) with S2's menus for both ([goal-s2-menus](../../memory/goal-s2-menus.md)).

## What the survey says, in one paragraph

The S1 stack already opens every S2 archive, its encrypted Lua (322/322 byte-exact on our Lua) and, once the type registry stops being hard-coded to S1, every narrative class (chores, dialogs, scenes, walk boxes, input maps, skeletons, event stores). FMOD banks rebuild byte-exact. What is new is mostly the look: textures v9, meshes v45, a second animation codec (CSPK2), a node-compiled material system (T3MaterialData) with D3D11/SM5 shaders, lightmap atlases, SH volumes and probes, HBAO, Bokeh DOF, and Enlighten real-time GI in 30 of 154 scenes. The real game runs under Wine + DXVK on the workstation to Ep201's first choice, but through D3D11, so it needs a new 64-bit harness. S2 calls 114 engine functions S1 never used, plus 119 S1 also calls but the port never bound.

## Proposed sub-projects

| # | Sub-project | Scope | Done when | Size |
|---|---|---|---|---|
| S2-0 | **Refactor** (decided) | Season as a parameter (registry, paths, slices, exe constants); split the oversized runtime/player/slicer files | S1 corpus and D1 byte-identical; `mcsm json s2` runs on the generated S2 registry | M |
| S2a | **Readers + first slice** | Generated S2 registry; T3Texture v9, D3DMesh v45/T3MeshData, CSPK2, T3MaterialData (read + carry into the slice); flow format: DlgNodeCancelChoices, DlgNodeStoryBoard; `.dss`, preload packages, llm | `mcsm slice s2 adv_orderHallTreasureRoom201` converts with 0 failures; every S2 class round-trips | M |
| S2b | **S2 exe harness** | 64-bit Rust dxgi/d3d11 proxy under Wine+DXVK; game-loop hook with fixed dt; Lua via the binding table (1,425 names with addresses); scene starts from the shipped DebugMenu Lua; frames, state, events; a 4th winelock slot | The harness steps Ep201's treasure room frame by frame, reads state and saves frames, as S1's does | L |
| S2c | **Playback** | Bindings (114 new + 119 never bound); S2's dialog UI (DialogChoices/DialogInstanceManager) and MultiQTE/StruggleQTE; Lua exe profile for MSVC 2015 x64 (re-check S1's x87/CRT quirks); chore additions (AutoActStatus, StyleIdleTransitions, new keyframe types, procedural IK); BlendGraph locomotion, TransitionMap emotions | The treasure room plays headless on S2's own Lua to the first choice; the event log matches the oracle's | L |
| S2d | **The look** | Re-trace S2's SM5 material/shader system; lightmap atlases (decode MeshSceneLightmapData), SH volumes, probes; HBAO, Bokeh DOF; S2's composer/post | The treasure room's frames match the oracle's to the D1 standard (s = 1.000 ± 0.005 on most frames) | L–XL |
| S2e | **Audio** | FMOD 1.09 additions: channelmix, objectpan, multiband EQ DSPs, timelocked multi instruments, in both mixers; a 64-bit FMOD 1.09.04 render oracle | The treasure room's mix matches the 1.09 oracle | M |
| S2f | **Menus** | S2's widget menu framework and screens (Main, Episodes, Saves, Options/Graphics/Audio/Controls, Pause, EndEpisode); offline variants of online entries | A new game starts from S2's main menu (Jesse picker, S1 import screen) | M |
| S2h | **Enlighten** (Q1: reimplement) | Trace and reimplement Enlighten's runtime GI solver from Minecraft2.exe (the SDK is compiled in; .enl is Geomerics' format): precomputed data, the runtime update, its outputs into the look | beaconTownOutskirts lit as the oracle, including lights changing in play | XL |
| S2g | **Widen** | The recap (`adv_previouslyOnMC201`), all of Ep201, then Ep202–205 with the episode check | New games play each episode to its end headless and in the player | L per episode |

Order: S2-0 → S2a → (S2b ∥ S2c) → S2d ∥ S2e → S2f → S2g, with S2h starting once S2b can trace the exe (Ep201's second scene, beaconTownOutskirts, needs it). S2b and S2c can run in parallel: playback can start against shipped data and the event-log oracle while the frame harness is built.

## Acceptance for the first slice (like S1's D1)

The treasure room from cs_Enter to the first timed choice ("Anything for a good story." / "Better to be truthful." / "It's your call, Lukas." / "..."):
- event log (chores, lines, sounds) equal to the exe's;
- frames registered against frame-exact oracle captures (the D1 standard);
- the mix within the oracle's tolerance;
- a D1-style reference (`d1_check.sh` equivalent) so later changes are checked for no change.

## Decisions (user, 2026-11-02)

Q1 **reimplement the Enlighten solver** (not the coordinator's recommendation); Q2 leave online features out, hide their entries; Q3 both import paths as the exe; Q4 the full 12-look picker, default look first; Q5 the treasure room first; Q6 exact trace as S1 (SMAA stays standard). The table below is the original question list.

### Original questions

| # | Question | Options | Coordinator's recommendation |
|---|---|---|---|
| Q1 | **Enlighten** (30 scenes; first: Ep201 beaconTownOutskirts) | (a) re-implement the runtime solver from the exe (XL); (b) bake its output per scene/state from the oracle; (c) static probe/lightmap lighting only | Decide at beaconTownOutskirts, with evidence: compare (c) against oracle frames there. If lights change during play, (b); (a) only if (b) can't cover a scene |
| Q2 | **Online features** (Crowd Play/TellNet, HLS Extras videos, Facebook/accounts) | leave out and hide the menu entries / stub them | Leave out, hide the entries — the same as S1's offline decision ([decision-offline-stats](../../memory/decision-offline-stats.md)); Crowd Play as a later mod if wanted |
| Q3 | **S1 → S2 save import** | the port's own S1 save store (its event log, as the exe reads `_saveslot<n>_id.estore`); the shipped generatedLog20x presets; both | Both, as the exe does: Continue imports the port's S1 store through the same cross-title path; New uses the presets |
| Q4 | **Jesse's looks** (S2 offers 12) | default only / the full picker | The full picker as shipped (it is Lua + data); the first slice uses the default look |
| Q5 | **First slice start** | the recap first (2,092 files / 388 MB, the real new-game path) or the treasure room directly (1,135 files / 83 MB) | The treasure room first (smaller, one cutscene + a choice, no recap of S1 scenes), the recap right after in S2g |
| Q6 | **The look's fidelity bar** | trace S2's SM5 shaders exactly (as S1's .fmat) / an approximation | Exact trace, as S1; AA stays the SMAA decision ([decision-smaa-standard](../../memory/decision-smaa-standard.md)) |

## Risks

- **The look is the biggest unknown:** 35k SM5 shaders from a node-compiled material system; lightmap mapping undecoded; Enlighten opaque.
- **The 64-bit harness:** MSVC 2015 x64 layouts, a separate RenderThread, no shipped debug menu (its Lua ships, so scene starts should still work).
- **Lua number and text behaviour** may differ from S1's x87/CRT build; needs an exe profile.
- **Disk:** S2's textures are 14.3 GB uncompressed (13.7 GB lightmaps); slices of whole episodes will be larger than S1's (Mac ~20 GB free, workstation HDD 19 GB).
