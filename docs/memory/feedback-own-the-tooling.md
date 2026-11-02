---
name: feedback-own-the-tooling
description: Keep all research, patches and derived tools in this repo; no PRs or upstream contributions; push to origin is allowed (2026-10-14); we write our own tools derived from open knowledge
type: feedback
---

As of 2026-10-10: keep every relevant patch, research artifact and tool inside this repository. Work is merged locally, with no PRs. Since 2026-10-14 the repo has a remote, `origin` on GitHub (a private repo; its URL is in the checkout's git config), and pushing to it is allowed (user: "i added remote, you can now push things"); `main` and `sp4` track it. "We bring our own derived tools": rather than depending on outside tools at run time, we write our own, derived from public knowledge and our own reverse engineering.

**Why:** the user wants the project to be self-contained and fully owned.

**How to apply:**
- Research scripts and reports go in `research/<date>/`, and curated facts in `docs/formats/`.
- Anything derived from game content (dumps, disassembly, decrypted scripts) goes under `MCSM_DATA` (`data/research/`, [[storage-data-location]]), never into git — check before every push.
- When finishing a branch, merge locally and push; don't open a PR.
- Prefer our own implementations over third-party runtimes (e.g. FMOD) when that's feasible. Third-party code stays reference-only ([[decision-prior-art-as-reference]]).
- This is about the game's formats and engine behaviour. General infrastructure (audio device I/O, allocators, queues, codecs, platform glue) comes from established libraries ([[feedback-use-libraries]]).
