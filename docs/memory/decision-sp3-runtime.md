---
name: decision-sp3-runtime
description: Approved SP3 (runtime core) decisions 2026-10-10 — target = treehouse opening to the 1st choice's default branch; Telltale shaders (.fmat); public footage as visual reference; CrossOver bottle with the game's FMOD 1.06 DLLs as the audio oracle
type: project
---

The user answered the SP3 proposal (`docs/superpowers/specs/2026-10-10-sp3-runtime-proposal.md`) on 2026-10-10:
- **D1 target = A.** The treehouse opening plays from scene open through the first choice's timeout/default branch, about 50 s of continuous cutscene. A scripted Dart driver stands in for SP4.
- **D2 look = B.** S1's traced D3D9 shading as custom flutter_scene `.fmat` materials, with CPU light selection, light groups, probe SH, the light-composer rig and depth fog; then shadows and outlines.
- **D4 visual reference:** frames from public playthrough footage, for comparison only. They're kept on the external drive, never in the repo.
- **D4 audio oracle:** "i have crossover available so we can make a prefix there". The user has CrossOver 26.3, so a CrossOver bottle runs the game's own FMOD 1.06 DLLs as a dev-only reference. A bottle may also run the original game for reference frames, if that works.
- **Not asked; executor rulings in the proposal:** D0 prerequisite fixes (episode-scoped mounting, converter gaps), D3 own pure-Dart mixer with flutter_soloud as the sink, D5 lip sync reimplemented from `Mouth.lua`, D6 package layout.

**Why:** fidelity first ([[decision-faithful-re-custom-flow-format]]), using our own tooling ([[feedback-own-the-tooling]]).

**How to apply:**
- Don't re-ask these.
- Bottles hold Windows binaries, so they live off the internal disk where possible. Nothing from a bottle or a capture is committed.
- Related: [[decision-sp2-converters]], [[storage-external-drive]].
