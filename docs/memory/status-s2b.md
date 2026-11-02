---
name: status-s2b
description: S2b done 2026-11-02 — the S2 exe harness (d3d11.dll proxy, Rust x64) drives Minecraft2.exe under Wine like S1's harness; debug starts, frame-exact deterministic captures, state, choices by click, events; what's still missing
type: project
---

Built by agent s2b on `fix-s2b` (S2 roadmap S2b, [decision-s2-roadmap](decision-s2-roadmap.md)). Design + results: `docs/superpowers/specs/2026-11-02-s2-harness-design.md`; how to use: [reference-exe-oracle](reference-exe-oracle.md) "S2 oracle", `tools/oracle/harness/README.md` and `tools/oracle/wine/README.md` "S2"; addresses: docs/formats/engine-api.md "S2 exe". Evidence: `data/evidence/s2b/`.

**Works:** cold start → `debug-start Minecraft201 "Treasure Room Intro"` (7 s; restart 4 s) → stepping at any fixed dt → frame-exact PNGs (byte-identical across launches: 1/30 s 150/150 ×3 launches, 1/60 s 297–298/300; faces while talking 142–143/150) → agents/chores/dialog/choices → `click ui_dialog_mouse2` picks "Better to be truthful." → events (chore_start/end, sound GUIDs with `fmod on`, lines, scenes). State identical across launches.

**Found on the way (for S2c/S2d):** S2's `math.random` is stock Lua's CRT `rand()` (not the engine generator as in S1); `RandomSeed(0)` seeds both from `time()`; particle emitters with seed 0 and the audio thread seed from QueryPerformanceCounter; the debug start's treasure room has two coplanar banner agents (Ellie's and Magnus') both visible, so the exe's own picture changes per launch there (open: does the shipped game hide one?); the engine's save indicator runs on the wall clock; a Telltale `String` is MSVC's string one qword in.

**Missing:** `pad` (DirectInput stand-in), `visible` events, S2 gdb scripts/apitrace, the 1/60 s ±1-level residue in 3 of 300 frames (not traced), audio positions (no device, as S1).

**How to apply:** S2c's event-log oracle and S2d's frame references come from here; take the slot with `winelock.sh --s2`, keep `MCSM_HARNESS_SEED` pinned, align on chore time (frame counters differ per launch), and remove the duplicate banner when frames must repeat.
