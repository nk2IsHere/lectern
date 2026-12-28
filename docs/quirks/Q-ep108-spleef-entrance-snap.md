---
id: Q-ep108-spleef-entrance-snap
title: An exchange replaces an idle in one frame without a cut; Lukas turns 90° on the spot
where: Ep108 adv_arenaSpleef, "Keep moving!" (env_arenaSpleef_cs_Enter_6 to cs_Enter_3)
kind: faithful
added: 2026-11-02
evidence: [ORACLE ep108 env_arenaSpleef_cs_Enter_3]
---

**Shipped behaviour.**
The choice waits for Petra's line, then `cs_Enter_3` replaces the `cs_Enter_6` idle in one frame without a camera cut.
Lukas turns 90° on the spot and Jesse rises 0.039 m.

**Evidence.**
Wine oracle in 1/60 s steps: Lukas q (0.4961, −0.8683) and Jesse y 0.100 in one frame, q (−0.2632, −0.9647) and y 0.139 in the next, the same values as the port's replay.

**Patch idea.**
Blend the idle's last pose into the exchange's first; part of the smooth-transitions mod idea.
The mod Original Game Fixes leaves it. An easing over 0.2 s was tried and showed wrong poses in the player.
