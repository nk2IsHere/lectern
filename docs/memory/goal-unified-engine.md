---
name: goal-unified-engine
description: Future plan — once S1 and S2 are both sliced and playable, one uniform engine for both seasons (rendering, runtime, UI), with S1 migrated to S2's formats as far as needed
type: project
---

The user, 2026-10-25: "as a point after s1 and s2 are sliced and workable is to make engine uniform (as in, not s1-only and s2-only) and unitary in rendering and handling. we will migrate s1 as much as necessary including its ui to s2 format."

**Why:** two season-specific engines would double every fix and feature; S2's Telltale Tool is newer (64-bit exe, MSV6, unknown added features), so it is the common target.

**How to apply:**
- Order: S1 to the end, then S2 sliced and playable (starting with a survey: new exe, formats, features), then unify.
- Unify = one runtime, one renderer and one handling path for both seasons; S1's data (including its UI) is converted to S2's formats where they differ, not the other way round.
- Until then, avoid S1-only shortcuts that would be hard to fold in later: keep season differences in data and clearly marked code paths, not baked into shared code. The S2-style menus ([[goal-s2-menus]]) are part of this.

Related: [[goal-s2-menus]], [[goal-editor]], [[decision-faithful-re-custom-flow-format]].
