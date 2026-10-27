---
name: decision-finish-s1-first
description: Before any S2 work, finish every S1 run (Ep108, the perf round, the open bugs); the user then plays S1 sessions and reports bugs (cut jumps de-emphasised); after the Ep105–108 bugs, a refactoring session; then S2
type: project
---

User, 2026-10-27: "before s2 lets finalize all runs related to s1, and ill do game sessions and report bugs (with less emphasis on cut jumps as they were proven to be related to the bugs in game itself)".

**Why:** S1 should be finished and stable before the S2 survey starts. Cut jumps (camera/animation snaps at cuts) have repeatedly turned out to be in the shipped game's data (exe evidence), so they're no longer worth the user's reporting time.

**How to apply:**
- Order: finish ep108 (new games to the end, the credits music, the live slice), perf4 (memory, the remaining scenes, the closing measurement), then the open S1 bugs: the TownFairHall applause loop restarting every frame, and the main-menu differences from the exe (TTG Account button, news panel, an extra Episodes button, key-art characters). No S2 work until these are done.
- Then the user plays S1 sessions and reports bugs with F7/F12. Group them by cause and send them to agents, as before ([[feedback-no-skipped-bugs]]).
- Cut jumps: the user will report fewer of them. When one is reported, a quick data/exe check that it's the game's own is enough; don't open deep investigations into cut snaps by default.
- Related: [[goal-unified-engine]], [[status-handover-2026-10-25]].

User, 2026-10-27 (later): "before we start s2 but after we are done with bugs of s1 eps 105-108 i'd like to have refactoring session". Order: S1 runs → the user's play sessions and the Ep105–108 bug fixes → **a refactoring session** (scope to agree with the user when it starts) → S2.
