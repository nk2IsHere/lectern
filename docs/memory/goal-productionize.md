---
name: goal-productionize
description: After the S2 port and before mods/patching and the editor, a productionizing phase — wholesale comment cleanup and a restructure into small single-purpose files (likely a hard limit under 1k lines), enforced from then on
type: project
---

User, 2026-11-02 (work paused): "many files have now a lot of claudish and very complex and overinflated comments. we must clean this up wholesale. also, many files in project are multi-thousand-line hives with many classes/code groups pasted into one file, we must restructure the project and keep that structure. maybe even force files below 1k lines." Then: "this is for after s2 port, when we will be productionalizing it, but before patching/editor/so on."

**When:** a dedicated phase after S2 is ported ([[decision-s2-roadmap]]) and before the mod/patch work ([[decision-mod-patch-list]], [[goal-smooth-transitions]]) and the editor ([[goal-editor]]). Not part of the current short refactor (refactor1: season as a parameter + the first splits, [[decision-s2-start]]).

**What:**
- **Comments, wholesale:** cut the long, over-explained, report-style comments down to what a reader needs — the why, the traced source as a short tag (exe address / [ORACLE]); history and investigation narrative belong in docs/formats and git, not in code.
- **Structure:** split multi-thousand-line files that hold many classes or code groups into a clear package/module layout of small single-purpose files, then keep that structure.
- **Enforce it:** probably a hard file-size limit (under 1,000 lines) checked by the landing gate for our own code (third_party and generated files excluded), plus a comment-style rule in the agent brief. Decide the exact limit when the phase starts.

**How to apply:** don't start this before S2 is ported. Until then, new code shouldn't make it worse where that's cheap (no new thousand-line files, no essay comments), but no cleanup sweeps.
