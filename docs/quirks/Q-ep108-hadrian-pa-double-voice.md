---
id: Q-ep108-hadrian-pa-double-voice
title: Hadrian's choice-idle line plays dry and through the arena PA at once
where: Ep108 adv_arenaWalls, env_arenaWalls_cs_gladsRushIn_17
kind: faithful
added: 2026-11-02
evidence: [ORACLE ep108 env_arenaWalls_cs_gladsRushIn_17]
---

**Shipped behaviour.**
For Hadrian's "I'm SURE that the slaughter will commence soon, right?" the chore plays the dry line (LanguageRes, `LangRes Volume` 1 until 1.84 s, then 0) and the arena-PA copy `event:/108/108 Common/Com NV/ArenaWalls_Processed/Hadrian/367698203_Processed` (SoundEventData, contribution 0.43 until 1.75 s, then 1.0) together.
The line is heard twice over (dry voice plus PA copy) and changes voice 1.8 s in, which sounds like the line starting again.
The two recordings are time-aligned (envelope lag 0.02 s).

**Evidence.**
Wine oracle: the PA copy starts one frame before the dry voice and rises to 0.4267; the dry voice goes to 0 at 1.9 s and the PA copy to 1.0, as the port's bridge commands.

**Patch idea.**
Play only the PA copy for the announcers (or only the dry line).
