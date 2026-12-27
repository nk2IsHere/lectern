---
id: Q-ep106-blackout-lit-eyes
title: In blackout shots the characters' eye sockets stay lit in black faces
where: Ep106 blackouts in adv_creepyMansionInterior and adv_creepyMansionInteriorChase
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep106 cs_torqueDawgDies_7]
---

**Shipped behaviour.**
When the lights go out (`Render LightEnv Enable` false on the characters, the light rig keyed black, the set's `Render Diffuse Color` black), the characters' faces go black but their eye sockets stay lit.
The eye quad (one iris texel, `skM1_jesseMale_eyes`, 1 mm behind the face) and the socket's back wall show as a green or white square and a dark red square in a black frame.
Seen in `cs_torqueDawgDies_7` at 3.12 s, `env_creepyMansionInterior_dinner_cs_dinnerOutro_9` at 1.76 s and `clues2_cs_Enter_2` at 0.21 s.

**Evidence.**
Wine oracle at the same chore times, after the debug start's fade-in: green eye (7, 35, 15) and white eye 174 against the port's (7, 38, 16) and 176 in `cs_torqueDawgDies_7`; iris (8, 44, 18) and socket (40, 18, 19) against the port's (9, 48, 19) and (40, 20, 20) in `clues2_cs_Enter_2`.

**Patch idea.**
Not in Original Game Fixes, as the artists meant it. In a blackout the game gives each character a texture of its own,
such as `skM1_jesseBlackout`, which is black all over but for the eyes in their colours. All sets of the character have
the same light. [LOCAL textures]
