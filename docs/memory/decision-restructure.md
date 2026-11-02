---
name: decision-restructure
description: Decisions for the restructure (2026-11-02) — private material in a gitignored private/ repo, repo private now and later published as a snapshot, 1,000/500 line limits, no exe addresses in public code, quotes dropped, old docs archived privately
type: project
---

The user's answers on the restructure design (`docs/superpowers/specs/2026-11-02-restructure-design.md`), 2026-11-02:

1. **Repo and history:** the GitHub repo is private now; later the public repo will be a snapshot of the private one. No history rewrite — clean forward.
2. **Private material** lives in a separate private git repo checked out at a gitignored `private/`: notes and wishes, machine setup (hosts, paths, accounts, VMs, workstation, tablet), the gate scripts, archived plans/reports/research. Scripts read machine details from env vars or private config. Secrets (e.g. the VM account password found in an oracle script and a memory file) leave the public tree.
3. **File size:** hard limit 1,000 lines (gate fails), soft 500 (warning); maybe 800 hard after S2.
4. **Mods list:** public one-file-per-entry quirk notes (what the original does, with evidence, neutral wording) + a private wishlist.
5. **User quotes:** dropped entirely; public files state decisions neutrally.
6. **Old plans, reports, research notes:** archived in `private/`, removed from the public tree.
7. **Exe addresses:** public code must not refer to exe addresses at all; they live in docs/formats, memory and research notes. Code comments keep only the why.
8. **Non-verbatim refactors** (GameSession state, runSlice/SliceWalk.walk, probe/check tools, realtime tick) approved, each landing with corpus same, D1 byte-identical, tests green.
9. **`.claude/`** gitignored.
10. **Engine patches:** neutral author lines; the release repo name from private config/env.
11. **Gate scripts:** in the private repo.

**How to apply:** run the design's phases after refactor1 lands, with these choices in place of the spec's open questions; the S2 research (Enlighten package) continues alongside per [[goal-productionize]].
