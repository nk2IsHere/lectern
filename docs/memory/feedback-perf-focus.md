---
name: feedback-perf-focus
description: Performance work now targets only the heavy scenes (crowds, mesh-heavy); no more chasing milliseconds in scenes that are already fast; another perf run requested for later (2026-11-01)
type: feedback
---

User, 2026-10-25, after perf2's sweep (most scenes 65–113 fps; p99 still over 16.7 ms nearly everywhere under load): "take mcsm7 next, then finalizing perf runs. generally, i don't think chasing milliseconds will help now since most scenes, except the ones specifically loaded with characters or other meshes, are fast already".

**Why:** most scenes already run well; the remaining real problem is per-draw cost in crowd and mesh-heavy scenes. Shaving fractions of a millisecond elsewhere costs agent time for little the user can feel.

**How to apply:**
- Order: the mcsm7 engine patch next (batched/recorded draws, pipeline handles, cheaper render passes, cheap texture uploads, MRT if the single G-buffer pass needs it), then one final perf round: the single G-buffer pass ([[decision-instance-everything]]), instancing, and a closing measurement — aimed at crowd/mesh-heavy scenes (TownFair group, Ellie scenes, Wilderness, Soren Courtyard/Valley, Ep103 mansion/lab).
- Don't open new micro-optimisation work on scenes that already run well; report them as fine.
- [[goal-60fps]] stays the target for the heavy scenes.

User, 2026-10-26, on the final perf round: "remember not to chase microseconds". The final round makes the big structural changes (one G-buffer pass, instancing, mcsm7) and takes a closing measurement. It does not keep shaving µs per draw or ms per frame once those land; if a heavy scene is still over target after them, report why instead of grinding on small cuts.

User, 2026-10-27, after perf3 showed the remaining slow frames are the sim isolate and the UI's per-item Dart work (not draws): "do the dart object work you proposed" — a Dart-side round (perf4: sim tick, UI per-item work, recap load spikes) toward [[goal-60fps]], same byte-identical rule, structural causes first.

User, 2026-11-01, after the fx1–fx5 visual work (type-9 cascaded shadows for every type-3/9 light, shadow screen tiles at ~0.85 ms CPU, glow on unclamped HDR every frame FX Bloom Intensity > 0): "sidenote for future - another performance run would be good". Not scheduled yet: queue it at a sensible point in the plan (alongside or after the user's S1 play-test bugs, before S2). Start with a fresh per-scene measurement against [[goal-60fps]] on a quiet machine, since those landings added shadow passes and CPU work; same rules as above (heavy scenes, structural causes, no µs chasing, frames byte-identical).
