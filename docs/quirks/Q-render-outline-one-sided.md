---
id: Q-render-outline-one-sided
title: The toon selection outline shows on one side only under steep cameras
where: Ep107 adv_badlandsTownExcavated, env_badlandsTownExcavated_cs_zombieReveal_13 at 16.82 s (every outlined agent)
kind: faithful
added: 2026-11-02
evidence: [ORACLE ep107 env_badlandsTownExcavated_cs_zombieReveal_13]
---

**Shipped behaviour.**
ZombieJesse's cyan selection outline shows only along the top and left edges under the steep top-down camera.
VS 4002 pushes each hull vertex along its normalised projected toon normal, so faces turned toward the camera all move the same way and the band comes out on one side (docs/formats/telltale/visual/post.md "Toon outline").

**Evidence.**
Wine harness on the same three choices, seeked to 16.8248 s: the exe draws the same one-sided band.

**Patch idea.**
Push by the unnormalised projected normal (a band of even width around the silhouette), or a screen-space outline.
