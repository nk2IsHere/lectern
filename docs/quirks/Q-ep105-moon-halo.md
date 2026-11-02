---
id: Q-ep105-moon-halo
title: The moon's halo is the moon mesh's own second set, a soft blue ring with no bloom
where: Ep105 adv_jungleFortressNight, the moon
kind: enhancement
added: 2026-10-29
evidence: [ORACLE ep105 adv_jungleFortressNight moon]
---

**Shipped behaviour.**
The moon has no separate billboard.
Its halo is the mesh's own second set (`obj_moonFullTempleHubNight` set 1, texture `obj_glowMoonA`, alpha blend with vertex alpha), drawn after the moon.
The result is a soft blue halo around the blocky moon.

**Evidence.**
Exe harness camera shot from the reported camera: the exe shows the same halo as the port.

**Patch idea.**
A larger or brighter moon glow (bloom) as an option.
