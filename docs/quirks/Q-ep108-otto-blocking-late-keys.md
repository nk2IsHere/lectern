---
id: Q-ep108-otto-blocking-late-keys
title: Harper and Jesse jump 1 m two frames after a cut because their keys sit late
where: Ep108 adv_arenaSpleef, env_arenaSpleef_cs_oldBuilderDrama_17 at 5.357 s
kind: faithful
added: 2026-11-02
evidence: [ORACLE ep108 env_arenaSpleef_cs_oldBuilderDrama_17]
---

**Shipped behaviour.**
On Otto's "I must say, this return IS unexpected." the camera, Otto, Slab and Clutch cut at chore 5.357 s, but Harper's and Jesse's `absoluteNode` keys sit at 5.39 s.
For two frames at 60 fps they stand at the last shot's places, then jump about 1 m.

**Evidence.**
Wine oracle: at 5.367 and 5.383 s Harper (0.048, 0.029, 21.684) and Jesse (0.166, −0.881, 17.779); at 5.400 s Harper (0.873, 0.118, 21.055) and Jesse (−0.545, −0.965, 16.964), the port's values.

**Patch idea.**
Move the two blocking keys onto the cut (5.357 s).
The mod Original Game Fixes corrects it, by a rule for every chore of this kind.
