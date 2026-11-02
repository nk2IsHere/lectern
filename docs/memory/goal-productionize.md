---
name: goal-productionize
description: After the S2 port and before mods/patching and the editor, a productionizing phase — wholesale comment cleanup, a restructure into small single-purpose files (likely a hard limit under 1k lines), curated docs/memory, and the user's personal material (mod list, workstation/VM setup) made private
type: project
---

User, 2026-11-02 (work paused): "many files have now a lot of claudish and very complex and overinflated comments. we must clean this up wholesale. also, many files in project are multi-thousand-line hives with many classes/code groups pasted into one file, we must restructure the project and keep that structure. maybe even force files below 1k lines." Then: "this is for after s2 port, when we will be productionalizing it, but before patching/editor/so on." And: "also in the same goal, i want documentation/memories doctored and all my personal discussions (like mod list), worstations, vm setup anything about it privatized".

**When:** a dedicated phase after S2 is ported ([[decision-s2-roadmap]]) and before the mod/patch work ([[decision-mod-patch-list]], [[goal-smooth-transitions]]) and the editor ([[goal-editor]]). Not part of the current short refactor (refactor1: season as a parameter + the first splits, [[decision-s2-start]]).

**What:**
- **Comments, wholesale:** cut the long, over-explained, report-style comments down to what a reader needs — the why, the traced source as a short tag (exe address / [ORACLE]); history and investigation narrative belong in docs/formats and git, not in code.
- **Structure:** split multi-thousand-line files that hold many classes or code groups into a clear package/module layout of small single-purpose files, then keep that structure.
- **Docs and memory, curated:** edit docs/ and docs/memory/ into maintained documentation — merge, prune stale status/handover notes, fix contradictions — rather than an append-only log.
- **Private material out of the repo:** the user's personal discussions and wishes (the mod list and similar notes in their words), workstation, VM, tablet and other machine setup (hosts, paths, accounts), and anything else about them personally move to a private place (e.g. a private repo or a gitignored area), with the public repo keeping only what the project needs. User, 2026-11-02: "i want documentation/memories doctored and all my personal discussions (like mod list), worstations, vm setup anything about it privatized".
- **Enforce it:** probably a hard file-size limit (under 1,000 lines) checked by the landing gate for our own code (third_party and generated files excluded), plus a comment-style rule in the agent brief. Decide the exact limit when the phase starts.

**How to apply:** don't start this before S2 is ported. Until then, new code shouldn't make it worse where that's cheap (no new thousand-line files, no essay comments), but no cleanup sweeps.
