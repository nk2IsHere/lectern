---
id: Q-audio-dialogue-level
title: Dialogue sits quiet against ambience and effects in some scenes
where: Dialogue level against ambience and effects (e.g. Ep105 adv_newWorld, adv_skylandTownDestroyed)
kind: enhancement
added: 2026-10-28
evidence: [ORACLE ep105 adv_newWorld mix]
---

**Shipped behaviour.**
In some scenes the dialogue is quiet against the ambience and effects.
The voice chain (Langs EQ, pan, reverb) and the scenes' ambience and SFX volumes are the shipped mix.

**Evidence.**
The voice chain matches FMOD 1.06 within 0.3 dB (CrossOver oracle), and the ambience and SFX volumes equal what the exe sends to FMOD (exe harness).

**Patch idea.**
An optional dialogue-forward mix: louder voice, or ducking of ambience and SFX under lines, plus separate voice, music and SFX sliders.
Settings, Audio has a volume of its own for voices, effects and ambience beside the game's two.
