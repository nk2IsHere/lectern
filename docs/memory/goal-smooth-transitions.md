---
name: goal-smooth-transitions
description: Future mod — smooth over the shipped game's snaps and pops at cuts and between chores (camera cut before blocking, transient root motion ending, unpositioned gaps), opt-in, faithful by default
type: project
---

User, 2026-11-01, after ep106d proved eight Ep106 position snaps faithful to the exe (mods rows 70–77): "in general it seems game doesnt handle blending in between scenes well. we should think about improving that".

**Why:** play-tests keep reporting snaps that turn out to be in the shipped data or the engine's rules, matched to the millimetre by the exe. They are faithful, but they look like bugs, and they recur in every episode.

**How to apply:**
- It is a mod ([[decision-mod-patch-list]]): off by default, the port stays faithful. Design it through brainstorm → spec when mod work starts (after S1 bugs and the refactoring, [[decision-finish-s1-first]]), not as one-off patches per scene.
- The cases so far, from the mods list: camera cut before the blocking keys move the characters (rows 70, 76); a clip's transient root motion ending and the agent returning to its base position (rows 71, 72, 75, 77; rows 47–49 in Ep105); an agent with nothing positioning it for a few frames (row 74); a turn clip fading in on a stale positioning key (row 73); cut-adjacent pops in Ep101/Ep102 (rows 54, 55). The rules behind them are in docs/formats/narrative.md ("Transient movers", "Handles") and [[status-location-capture]].
- A likely shape: detect a placement discontinuity on a frame with no camera cut and ease it over a few frames, or hold a cut until the blocking settles. Keep the sim's state exact (corpus, saves, snapshots); smoothing happens at presentation only, so it can be switched off and stays deterministic.
- New faithful snaps found in play still get a mods row; list them here as cases.
