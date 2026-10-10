---
name: status-sp2h
description: SP2h (episode-scoped mounting) is done — slices mount exactly the sets the game boots for the scene's episode (Ep101 = Minecraft101 + UI + Menu + JesseMale sets for male Jesse) in the exe's resource-set order; treehouse re-sliced; pre-2h slice counts are stale
type: project
---

As of 2026-10-10 on branch `sp3-runtime`:
- **Mounting:** `mcsm slice` mounts an episode profile, not the global winner.
  - Profile = the constant sets + the episode set + its config prop's `SubProject - Resource Sets` + (male Jesse) `JesseMale`, `JesseMale<n>`, `JesseMaleChores<n>`.
  - Unregistered archives are excluded.
  - The episode is inferred from the scene; `--episode` and `--jesse` (default male) override it. The manifest records `profile`.
- **Order:** the search order follows GameApp.exe's resource-set model. There is one set per `setName`, with priority from its first member. Boot sets come first, and ties keep enable order.
  - The exe's random per-launch `pairs()` order is fixed to one real launch.
  - Constant `PC_P_M101` shadows the male patch `PC_P_J101` / `PC_P_JC101`, as in the shipped game.
- **Treehouse, re-sliced:** 2,713 converted, 0 failed, 89 unresolved; Olivia and Axel now use their Ep101 models. The dlog and landb now come from `PC_P_M101`.
- Report: `docs/reports/2026-10-10-sp2h-episode-mount.md`. Rule: `docs/formats/lua-and-resdesc.md` "Episode boot".

**Why:** fidelity. The global winner view picked later episodes' copies for 957 of 2,742 slice files (561 differ), including Ep101's own prologue dialog.

**How to apply:**
- Slices and everything built on them use the episode view.
- Counts in reports from before 2h are global-mount counts; re-derive any number a plan depends on.
- Other commands (`ls`, `cat`, `json`, `catalog`) still use the global mount, which is fine for format work.

Related: [[status-sp2d1]], [[decision-sp3-runtime]].
