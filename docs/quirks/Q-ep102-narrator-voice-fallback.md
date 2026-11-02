---
id: Q-ep102-narrator-voice-fallback
title: The Next Time On narrator lines play as low-level FMOD channels, not Studio events
where: Ep102 adv_nextTimeOnMC102, Narrator lines
kind: faithful
added: 2026-10-23
evidence: [ORACLE ep102 adv_nextTimeOnMC102]
---

**Shipped behaviour.**
The Narrator has no Dialog Event, so the exe plays each line as a low-level FMOD channel in `bus:/Voice` (the LanguageRes fallback 0x627988, `System::playSound` at each line start).
The lines are heard; a check that watched only Studio events misses them.
The port plays them the same way (docs/formats/telltale/sound-runtime.md "Voice").

**Evidence.**
Wine harness, the "Next Time On" debug start: `System::playSound` at each line start (frames 377 and 585).

**Patch idea.**
None needed.
