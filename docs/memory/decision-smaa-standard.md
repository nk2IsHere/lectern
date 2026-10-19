---
name: decision-smaa-standard
description: SMAA in the look is the standard SMAA 1x, not an exact trace of the exe's — the user prefers a working, slightly different AA over a long trace
type: feedback
---

User, 2026-10-19: "as for smaa, don't overthink it, better do something else even if its just a bit different, as long as it works."

**Why:** anti-aliasing is a finishing touch. Tracing the exe's SMAA exactly (preset, passes, textures) was costing a lot for little visible gain.

**How to apply:** SMAA is the standard reference SMAA 1x (stock preset and area/search textures), placed after tone mapping and glow and before UI, chosen by the game's `FX anti-aliasing` pref and Render Quality (`--aa=` overrides). docs/formats/visual.md says it isn't traced from the exe. This covers anti-aliasing only; everything else still follows the exe exactly ([[decision-faithful-re-custom-flow-format]], [[status-render-quality]]).
