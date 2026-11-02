---
id: Q-ep104-command-block-smoke
title: Dark-smoke sprites near the camera in the command-block flash land by chance
where: Ep104 adv_witherstormInterior, env_witherstormInterior_cs_jesseKillsWitherStorm_1 1.200–1.267 s
kind: faithful
added: 2026-10-31
evidence: [ORACLE ep104 cs_jesseKillsWitherStorm_1]
---

**Shipped behaviour.**
The pale blocky squares in the flash (one large at the lower left, a small checker by the bright edge) are `fx_explosionSmokeDarkEmitter`'s dark-smoke sprites from the nested `fx_explosionCreeper_explode.chore`.
67 particles spawn around the command block in the frames at 1.000 and 1.033 s, at positions drawn from the never-seeded generator 0xda3f94.
Which of them lands near the camera is chance.

**Evidence.**
Wine oracle with gdb on 0x7f1bd0: the bucket's live count goes 34 → 67 in the exe as in the port.
One more frame before the ChorePlay and the exe shows no square at 1.2 s; 60 more and it shows one at the upper left.

**Patch idea.**
As [Q-vfx-particle-spawn-generator](Q-vfx-particle-spawn-generator.md): one engine generator in the exe's order would put the smoke where a given exe run does.
