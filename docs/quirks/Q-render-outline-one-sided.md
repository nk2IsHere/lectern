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
Done in Original Game Fixes ([look](../areas/look.md) "Corrections of the original games"). VS 4002 also pushes the hull
back, by up to 0.001 in the depth of the screen. That way grows with the square of the distance and is some metres here,
so the ground right behind the figure hides the band at its lower edges. The hull stays within 0.3 metres of its mesh
there.
