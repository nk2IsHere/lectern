---
name: status-ep103
description: Ep103 (2026-10-20, branch fix-ep103) — boot (PreviouslyOn over six adv_previouslyOn* copies), whole-episode slice (18,030 / 1,123 unresolved / 106 gaps), every scene enters headless with 0 unbound names, AgentDistanceToAgent bound, the Ep102→Ep103 hand-over works through the existing per-episode code, a new game plays to TheEndMansion's Wool World free walk
type: project
---

As of 2026-10-20 on branch `fix-ep103`. Plan: `docs/superpowers/plans/2026-10-20-ep103.md`.

- **Boot:** `Minecraft103` + `UI` + `Menu` (+ `JesseMale`, `JesseMale103`, `JesseMaleChores103`); first script `PreviouslyOn` (`adv_previouslyOnMC103`), whose SceneLoader adds six shipped copies `adv_previouslyOn<Scene>` (SorenInterior twice, TownFairDestroyed, WildernessTile, MagnusInterior *or* EllieCourtyard by the Ep101 branch, TempleHubDusk); then SorenInterior. Ten scenes in the "Script to Scene Map"; five scenes play two or three dialogs each, all listed in the "Dialog to Scene Map". Facts in `docs/formats/lua-and-resdesc.md` "Episode boot".
- **Slice:** `mcsm slice s1 --episode=Minecraft103 --views`: 18,030 converted, 0 failed, 1,123 unresolved, 106 clip gaps, 1.7 GB, in `data/work/slice-ep103/slices/ep103` (to be moved to `converted/s1/slices/ep103`). 698 of the 765 "named, but not in this boot" are Ep102 block meshes the recap copies' `obj_*Blocks.prop` agents name (shipped only in Minecraft102): a true absence.
- **Slicer (330a6bf, all episodes):** a nested chore walks only the one agent the engine instantiates per parent agent (remap, else `default`, bound to the parent's agent). Ep101 608 unresolved / 227 gaps (was 772 / 255) and gains Olivia's and Lukas's handPointRight; Ep102 729 / 185 (was 968 / 222) and gains Jesse's swim and Petra's fall into the water. The live ep101/ep102 slices need a reslice to get them.
- **Engine names:** `AgentDistanceToAgent` (0x7856e0, f72f0e3; CombatCreeperAI.lua in Ep101–103). Headless, every debug-menu scene enters with 0 unbound names and no ScriptErrors; `EngineFlushCache` is called only on PS3.
- **Hand-over:** no code change needed: `generatedChoiceLogs` and `bootEpisode`'s menu steps are per episode number, so the slice carries generatedLog101/102A/B and `--choices=random|A|B|save` works. Ep103 reads `Episode 102 - Fell into Maze` (102B true, 102A false), `Episode 101 - Build Choice` (a value → expression Map: 101A Creeper, 101B Enderman) and Ep101's keys. `test/choice_carry_ep103_data_test.dart` (slicedata, `$MCSM_EP103_SLICE`) checks the shipped sets, a slot that finished both episodes, and a slot that finished only Ep101 (Episodes Skipped ",2").
- **New game:** with `apps/mcsm_player/tool/routes/ep103.json` (scene-relative steps) A and B play the recap, SorenInterior, SorenGrinder (chored passage, zombie fight by clicks), SorenPortalRoom, TheEnd and TheEndMansion's ladder and trapdoor to the Wool World free walk (~1,530 s). Chored movement needs a fresh key press after each stop (a key held from before the movement doesn't move it).
- **Open:** routes from the Wool World on; untimed choices in SorenValley; a real-time play of the episode; the real-time player hasn't run Ep103 yet.

**Why:** overnight order item 3 (2026-10-18): Ep103 to Ep102's level.
**How to apply:** start Ep103 work from the plan; extend `routes/ep103.json` rather than starting a new route.
