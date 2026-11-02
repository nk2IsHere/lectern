---
id: Q-ep106-lever-sword-swing
title: Jesse cuts the lever with a sword swing before breaking it off
where: Ep106 adv_creepyGraveyardTrap, env_creepyGraveyardTrap_timer_useLeverControlPanel_2 ~6.6 s
kind: story
added: 2026-11-01
evidence: [LOCAL]
---

**Shipped behaviour.**
The chore has Jesse swing the diamond sword at the lever (`skM1_mineCraftGMHoldSwordOpen_swingSwordFastA.anm` with `obj_swordDiamond_jesse` and `fx_enchantedSwordLightSwitchOn`), then `skM1_action_jesseBreaksLeverOffCatchesIt`.
Swords don't cut levers.

**Evidence.**
Shipped animation data in the chore.

**Patch idea.**
Re-animate the beat with Jesse breaking the lever off by hand (or pulling it), without the sword swing.
