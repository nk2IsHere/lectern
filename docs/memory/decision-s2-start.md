---
name: decision-s2-start
description: S1 is done (all eight episodes played through, 2026-11-01); next a short refactor (season as a parameter, split the oversized files S2 will touch), then S2 starting with a survey + spec, not a direct slice
type: project
---

User, 2026-11-01, after finishing the Ep108 play-test: "it seems we are done with s1. time for s2". Asked about the 10-27 order ([[decision-finish-s1-first]]: S1 bugs → refactoring → S2), the user chose:

1. **A short refactor first**, not a full one: make the season a parameter instead of a hard-coded S1 assumption (paths, archives, exe-specific constants, slices), and split the oversized files S2 will touch (runtime, player, slicer). It starts once the Ep107/Ep108 bug agents have landed, so it doesn't fight their branches.
2. **S2 starts with a survey + spec**, not straight to a playable slice: an agent surveys the S2 install (s2/: 64-bit Minecraft2.exe, Oodle oo2core_5 archives, TTMediaEngine, fmodstudio64, the script and format versions) and reports what the S1 stack already reads and what is new. Then the S2 roadmap spec is written with the user (brainstorm → spec → plan, CLAUDE.md rules).

**How to apply:**
- The Ep108 play-test bugs (run 20261101-195923) and the Ep107 leftovers still finish under [[feedback-no-skipped-bugs]]; new S1 reports keep that treatment.
- The survey is research only (docs/formats, research/), so it can run beside the refactor; S2 code waits for the approved spec.
- Keep [[goal-unified-engine]] and [[goal-s2-menus]] in view: S2's formats become the target, S1 migrates to them later.
