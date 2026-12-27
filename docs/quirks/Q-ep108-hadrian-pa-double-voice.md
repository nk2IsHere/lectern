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

In the scene's other lines a shot of the announcers' box has the dry voice with a quiet PA copy (0.1 to 0.35) and a shot of the arena the PA copy alone. The camera of these lines is in the arena [LOCAL].
Mevia's answer in the same chore gets the dry voice at 6.2 s, Otto's line in `cs_emIsWithYou_2` and Hadrian's gasp in `cs_emIsWithYou_3` have both, and in `cs_justDirt_8` the dry voice goes on after the cut to the arena.

**Patch idea.**
Play only the PA copy in the shots of the arena.
The mod Original Game Fixes corrects it, for all five lines.
