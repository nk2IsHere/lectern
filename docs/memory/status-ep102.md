---
name: status-ep102
description: Ep102 survey (2026-10-17) — boot (PreviouslyOn recap over 8 Ep101 scenes, then NetherTransition), whole-episode slice at Ep101 parity, every scene enters headless with 0 unbound names; the Ep101→Ep102 choice hand-over (event log, generatedLog101A/B, --choices) is built
type: project
---

As of 2026-10-17 on branch `ep102`. Plan: `docs/superpowers/plans/2026-10-17-ep102.md`.

- **Boot:** `Minecraft102` + `UI` + `Menu` (+ `JesseMale`, `JesseMale102`, `JesseMaleChores102`); first script `PreviouslyOn` (`adv_previouslyOnMC102`), whose SceneLoader adds eight shipped Ep101 scene copies (`adv_*101.scene`) chain by chain; then `NetherTransition`. There is no direct Ep101 → Ep102 hand-over: Ep101 ends in the end-of-episode menu → main menu → Episode Select. Rules are in `docs/formats/lua-and-resdesc.md` "Episode boot".
- **Slice:** `mcsm slice s1 --episode=Minecraft102 --views`: 22,316 converted, 0 failed, 968 unresolved, 222 clip gaps, 2.2 GB (Ep101: 21,622 / 772 / 255). Built in `data/work/slice-ep102/`; the user moves it to `converted/s1/slices/ep102`.
- **Slicer (b714957):** a dialog binds its chores in every scene that plays it (scene agents' `Scene - Dialog`, and `Preload - Scene for Node Chain` scenes, which are now sliced as 3D scenes), at the scenes holding most of a chore's agents. Ep101 is unchanged.
- **Engine names traced and bound:** `DlgExchangeGetChore` (0x710de0) and `PhysicsSetDoneMovingCallback` (0x71e310, done-moving callbacks on script threads). Headless, every Ep102 scene (debug-menu scripts) enters with 0 unbound names and no ScriptErrors. A new game plays the recap and the NetherTransition opening up to the ghast combat, where the autopilot dies.
- **Choice hand-over (2026-10-17, branch `fix-carry`):** the engine's event log is built (`mcsm_game` event_log.dart; traced in engine-api.md "Event logs", `.estore` in metastream-and-files.md). Ep101 play logs "Executing Dialog Node" etc. into the save slot's `_saveslot1_id.estore`, kept in the user store (`saves/<dir>/estores/`). The Ep102 slice carries `generatedLog101A/B` (`estores/`, needs a reslice). A new Ep102 game runs the menu's steps (GenerateChoices, Menu_StartEpisode): `--choices=random|A|B|save` / the launcher's New game buttons; the route header's start records the set read. Checked: A → "Chose Ellie" false and the recap's Magnus branch; B → true and the Ellie branch; a slot that finished Ep101 reads its own log. Ep101's recording matches the shipped logs node for node where the choices agree.
- **Gaps closed (2026-10-17, branch `fix-ep102gaps`):** look-at `Rotate Host Node` is built (private node `<host>:procedural look`, narrative.md "Procedural_LookAt"; Calvin and IntellectualMaleB in EllieCourtyard, Magnus at the temple). `Nohr` in `cs_ootsArgue_24` is a true absence: the ootsArgue cutscene is a Dusk chore set, and `adv_templeHubDusk.scene` has no Nohr (no Ep102 script makes one), so the game plays it without him. Reuben's `walkAlt` warning was a stale WalkAnimator forward chore for one frame after the recap destroyed its scene (fixed in the game session; the clips are in the slice).
- **Recap picture (2026-10-17, branch `fix-recap`):** the recap was black because the player showed only the first active 3D scene, `adv_previouslyOnMC102` (nothing visible). The exe draws every active, unhidden scene with a camera, sorted by Scene Render Layer, priority, activation (0x482ba0; engine-api.md "Scenes"); the recap scene is layer 1, so the Ep101 copy (layer 0) is drawn first with its own camera. The player now shows the first 3D scene in that order and draws the other 3D scenes over it with the UI scenes. The "Walk Animation - Idle … not in the slice" warnings for the copies are a true absence: those chores live only in Minecraft101/JesseMaleChores101, which Ep102 doesn't enable (lua-and-resdesc.md "Episode boot"); no slicer change.
- **Open:**
  - routes for combat and free walk;
  - nobody has played Ep102 in the real-time player yet.

**Why:** the user's next target after Ep101.
**How to apply:** follow the plan's steps. Don't re-derive the boot. Multi-scene dialogs are handled in the slicer, not per scene.
