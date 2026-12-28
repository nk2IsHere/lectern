---
id: Q-ep201-cave-ambience-twice
title: The Cave of Wonders plays its creaky ambience twice once Lluna waits
where: Ep201 adv_caveWonders from env_caveWonders_cs_waitALlama_1
kind: enhancement
added: 2026-11-11
evidence: [ORACLE2 ep201 Cave Wonders debug start, waitALlama after cs_Enter_1]
---

**Shipped behaviour.**
`env_caveWonders_cs_Enter_1` keys `audio_eventEmitter_cave_amb_2` to `AMB_Cave_CreakyDirty` (looping, volume 0 → 0.5 over the chore), and `env_caveWonders_cs_waitALlama_1` keys the audio scene's ambience emitter to the same event at volume 1; both emitters keep playing, so two instances of the ambience sound at once (1.0 and 0.5).

**Evidence.**
In the exe the second instance starts (setVolume 0.857 where the enter chore still blends in, 1.0 after it) while the first plays on unstopped, and the Wilderness ambience stops; the port's run of the same order gives the same starts, stop and volumes [ORACLE2 data/evidence/audio201/oracle/cave3 against port/cave3].

**Patch idea.**
Stop the first emitter when the second starts.
The mod Original Game Fixes fades the first one out over a second as the second starts.
