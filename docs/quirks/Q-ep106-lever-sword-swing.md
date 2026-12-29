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

The blow is the cause of the rest of the scene: from 7.0 to 7.7 s the lever flies in an arc 1.5 m above its place, the camera of the next shot follows it up and down, and Jesse catches it with the left hand.
Jesse stands 2 m from the lever before the blow and as it breaks and also has the sword in the next scene, in which it goes away at 6.45 s [LOCAL].

**Patch idea.**
None with the game's own movements.
Breaking the lever off by hand would need another place for Jesse, a movement that ends with the lever in the hand and a new shot in place of the one that follows the flight.
The movements for levers in the game pull one that stays where it is.
