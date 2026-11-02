---
id: Q-vfx-enchanted-glint-idle-phase
title: Enchanted weapons' glint runs at a random phase from a never-seeded idle start
where: Ep105–108 enchanted weapons; e.g. Ep108 adv_arenaWalls cs_Enter_1 26.0–26.1 s, Ep105 adv_jungleFortressNight amb_hideBehindTree_2 7.8 s
kind: faithful
added: 2026-10-31
evidence: [ORACLE ep108 adv_arenaWalls cs_Enter_1]
---

**Shipped behaviour.**
The glint (`fx_enchantedWarp_detail` scrolling, a `Light Color Diffuse` tint and `Glow Intensity` 0 → 0.25 → 0 over 3 s) is the agent's Walk Animator idle `obj_enchantedDiamondSwordGlow_idle` (key 1a23907d9f49150b on every enchanted sword, axe, pickaxe and shovel agent).
Its start and time scale come from the never-seeded generator 0xda3f94, as in [Q-ep105-lightning-idle-phase](Q-ep105-lightning-idle-phase.md), so one side can look brighter or bluer than a given exe run.

**Evidence.**
Wine oracle: the axe's idle sat at 0.849 (scale 1.094) where the port's sat at 2.995 (scale 0.85).
With the port's idle time set into the exe (ControllerSetTime + ControllerPause, 0.080 at 26.100 s and 0.108 at 26.133 s) the exe axe matches the port's frame: the same cyan streaks, the axe region's mean colour within 0.5 levels.

**Patch idea.**
As [Q-ep104-flash-idle-phase](Q-ep104-flash-idle-phase.md): a deterministic seed for idle phases, or emulating 0xda3f94's draws.
