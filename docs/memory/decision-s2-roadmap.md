---
name: decision-s2-roadmap
description: The S2 roadmap is approved (2026-11-02) — refactor → readers + treasure-room slice → 64-bit harness ∥ playback → look ∥ audio → menus → widen, plus reimplementing Enlighten; six product decisions; run without check-ins
type: project
---

User, 2026-11-02, answering the S2 survey's questions and approving [the roadmap](../superpowers/specs/2026-11-02-s2-roadmap-proposal.md) ("Approve, go ahead"):

- **Enlighten:** reimplement its runtime GI solver from Minecraft2.exe (S2h, XL), not bake or static lighting.
- **Online features** (Crowd Play/TellNet, streamed Extras videos, Facebook/accounts): left out, menu entries hidden — as [decision-offline-stats](decision-offline-stats.md).
- **S1 → S2 choices:** both paths as the exe — Continue imports the port's own S1 save store through the cross-title path, New uses the shipped generatedLog20x presets.
- **Jesse:** the full 12-look picker as shipped; the first slice uses the default look.
- **First slice:** adv_orderHallTreasureRoom201 from cs_Enter to its first timed choice; the recap right after.
- **Look:** exact trace of S2's SM5 shaders and post (HBAO, Bokeh DOF) against the oracle, as S1; AA stays the standard SMAA ([decision-smaa-standard](decision-smaa-standard.md)).

**Why:** the survey showed the narrative stack carries over and the look, harness and Enlighten are the new work; the user wants S2 as faithful as S1.

**How to apply:** after refactor1 lands, write the S2a plan and start it; continue down the roadmap without check-ins ([feedback-autonomy](feedback-autonomy.md)), asking only for real product decisions. S2h starts once the S2 harness can trace the exe. Acceptance per slice is the D1 standard (event log, frame registration, mix, a reference for unchanged checks).
