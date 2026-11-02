---
id: Q-ep106-graveyard-sunrise-haze
title: The sunrise walk has plain distance fog only, no haze or volumetric light
where: Ep106 adv_creepyMansionGraveyard, env_creepyMansionGraveyard_cs_stampyHasAKey_19 ~9.4 s
kind: enhancement
added: 2026-11-01
evidence: [LOCAL]
---

**Shipped behaviour.**
The scene draws the sunrise with S1's plain distance fog only (fog 1–260 m from the shot's camera) and no haze or light-shaft meshes in this shot.
S1's passes have no volumetric fog; its light shafts elsewhere are additive meshes ([Q-ep105-light-shaft-fold-seam](Q-ep105-light-shaft-fold-seam.md)).

**Evidence.**
The scene's fog keys and meshes in the slice.

**Patch idea.**
A morning haze pass (height fog near the ground, warmer toward the sun) and volumetric sun shafts through the trees for this shot and other outdoor dawn and dusk scenes.
