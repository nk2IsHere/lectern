---
name: decision-state-snapshots
description: Full game-state snapshots written during play (scene changes + every few minutes) so dump replays start near the moment; approved 2026-10-28, built 2026-10-30 (status-snapshots)
type: project
---

User, 2026-10-28: dump replays don't scale. Every reproduction fast-forwards the run from the episode start at ~8× real time, so a dump at t≈6000 s near an episode's end costs ~12 min each time, and agents need several per bug. The user approved full state snapshots (option 1 of three: snapshots / sim-only fast-forward / start from the game's own autosaves): "we will do that but after bugfixing for ep 105".

This reverses the 2026-10-14 call in [[status-save-load]] ("a full Lua/memory snapshot was declined") and the 2026-10-13 "fast-forward rather than save states" in [[status-debug-tools]], made at Ep101 length.

**Why:** later episodes and S2 make late dumps the norm; exact replay must stay cheap for the "fixed means seen fixed at the user's moment" rule.

**How to apply:**
- Order: after the Ep105 fix agents (audio5, anim5, render5) land, before or alongside the Ep106–108 bug rounds; one dedicated agent.
- The sim writes its complete state (pure-Dart Lua VM, chore engine, runtime/agents, dialog/flow, audio engine state, RNG, store) at scene changes and every few minutes into the run dir; a replay loads the last snapshot before its target and plays only the route since then.
- Exactness check: a run replayed from a snapshot must match the straight replay (fingerprints, state dump, audio) — a missed piece of state shows as drift.
- Spec first (brainstorm → spec → plan), per CLAUDE.md.

**Outcome (2026-10-30, agent snap1):** built and proven exact — see [[status-snapshots]]. Product calls made on the way: 180 s between periodic snapshots plus scene opens (20 s apart at least); pruning keeps the last 600 s and the latest of each 300 s; no build id (validity is the route hash, so a snapshot holds the recording build's state: verify a fix whose effect starts earlier with `--snapshots=off`); real-time snapshots are written by a shadow process that replays the recording, because writing in the sim stalls it 70–150 ms and a shadow isolate's GC stalls the player's isolate group; every fast-forward now runs the audio bridge and resyncs at the target.
