---
name: status-ep102
description: Ep102 survey (2026-10-17) — boot (PreviouslyOn recap over 8 Ep101 scenes, then NetherTransition), whole-episode slice at Ep101 parity, every scene enters headless with 0 unbound names; the open gap is the Ep101→Ep102 choice hand-over (event log)
type: project
---

As of 2026-10-17 on branch `ep102`. Plan: `docs/superpowers/plans/2026-10-17-ep102.md`.

- **Boot:** `Minecraft102` + `UI` + `Menu` (+ `JesseMale`, `JesseMale102`, `JesseMaleChores102`); first script `PreviouslyOn` (`adv_previouslyOnMC102`), whose SceneLoader adds eight shipped Ep101 scene copies (`adv_*101.scene`) chain by chain; then `NetherTransition`. There is no direct Ep101 → Ep102 hand-over: Ep101 ends in the end-of-episode menu → main menu → Episode Select. Rules are in `docs/formats/lua-and-resdesc.md` "Episode boot".
- **Slice:** `mcsm slice s1 --episode=Minecraft102 --views`: 22,316 converted, 0 failed, 968 unresolved, 222 clip gaps, 2.2 GB (Ep101: 21,622 / 772 / 255). Built in `data/work/slice-ep102/`; the user moves it to `converted/s1/slices/ep102`.
- **Slicer (b714957):** a dialog binds its chores in every scene that plays it (scene agents' `Scene - Dialog`, and `Preload - Scene for Node Chain` scenes, which are now sliced as 3D scenes), at the scenes holding most of a chore's agents. Ep101 is unchanged.
- **Engine names traced and bound:** `DlgExchangeGetChore` (0x710de0) and `PhysicsSetDoneMovingCallback` (0x71e310, done-moving callbacks on script threads). Headless, every Ep102 scene (debug-menu scripts) enters with 0 unbound names and no ScriptErrors. A new game plays the recap and the NetherTransition opening up to the ghast combat, where the autopilot dies.
- **Open:**
  - the choice hand-over: no event log yet, so `QueryEventLog` returns `{}` and every Ep101 choice reads false (ruling R3 in the plan);
  - routes for combat and free walk;
  - the look-at mode `Rotate Host Node` (0x822fc0);
  - nobody has played Ep102 in the real-time player yet.

**Why:** the user's next target after Ep101.
**How to apply:** follow the plan's steps. Don't re-derive the boot. Multi-scene dialogs are handled in the slicer, not per scene.
