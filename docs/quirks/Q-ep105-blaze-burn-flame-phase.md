---
id: Q-ep105-blaze-burn-flame-phase
title: Where the Blaze's burn flame sits follows the Blaze's random idle phase
where: Ep105 adv_skylandTownDestroyed, amb_timerSurviveFirstBlaze_1 3.13–3.23 s
kind: faithful
added: 2026-10-31
evidence: [ORACLE ep105 amb_timerSurviveFirstBlaze_1]
---

**Shipped behaviour.**
The burn flame (`fx_actorBurn_fire`) is attached to the Blaze's root joint, which bobs with the Blaze's WalkAnimator idle (`skM0_idle_blaze`).
The idle has a random start and a random time scale in its Idle Scale Range 0.85–1.15 from the never-seeded generator (see [Q-ep105-lightning-idle-phase](Q-ep105-lightning-idle-phase.md)), so where the flame sits, and how much of its streak shows below the body, varies.

**Evidence.**
Wine oracle: the flame's world y at 3.133 s was 1.908 in one run and 1.972 with the idle held at time 0.5.
With the Blaze's idle set to the port's phase and scale (ControllerSetTime 2.2765, ControllerSetTimeScale 0.993) it is (−0.04572, 2.00318, −107.88625) against the port's (−0.04573, 2.00235, −107.88661), and the flames match.
Flipbook timing: docs/formats/telltale/visual/particles.md.

**Patch idea.**
As [Q-ep104-flash-idle-phase](Q-ep104-flash-idle-phase.md): one generator in the exe's order, or a seeded idle start, would make the flame land where a given exe run puts it.
