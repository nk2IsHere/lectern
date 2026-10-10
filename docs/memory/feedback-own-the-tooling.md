---
name: feedback-own-the-tooling
description: Keep all research, patches and derived tools in this repo; no PRs or upstream contributions; we write our own tools derived from open knowledge
type: feedback
---

As of 2026-10-10: keep every relevant patch, research artifact and tool inside this repository. Work is merged locally, with no PRs and no pushing to remotes unless the user asks. "We bring our own derived tools": rather than depending on outside tools at run time, we write our own, derived from public knowledge and our own reverse engineering.

**Why:** the user wants the project to be self-contained and fully owned.

**How to apply:**
- Research scripts and reports go in `research/<date>/`, and curated facts in `docs/formats/`.
- Anything derived from game content (dumps, disassembly, decrypted scripts) goes to `/Volumes/external/mcsm-data/research/`, never into git.
- When finishing a branch, merge locally; don't open a PR.
- Prefer our own implementations over third-party runtimes (e.g. FMOD) when that's feasible. Third-party code stays reference-only ([[decision-prior-art-as-reference]]).
