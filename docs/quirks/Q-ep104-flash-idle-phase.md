---
id: Q-ep104-flash-idle-phase
title: Lightning flashes, torch flickers and the Nether tunnel's loop fall at random phases from idle starts
where: Ep104 adv_forestChasm, adv_forestCave, adv_farlandsSwamp, adv_sorenCourtyard104Destroyed; Ep102 adv_theNetherTransition; Ep107 adv_badlandsTownExcavated
kind: faithful
added: 2026-10-31
evidence: [ORACLE ep104 adv_sorenCourtyard104Destroyed cs_Enter_3] [ORACLE ep104 farlandsSwamp cs_Enter_2 7.0 s, forestCave cs_Enter_1 14.8 s] [ORACLE ep102 theNetherTransition cs_arrival_31 1.7 s]
---

**Shipped behaviour.**
The Wither's lightning flash (`fx_lightningFlashWither_idle`), Ep107's `fx_lightFlickerBuildingChippingExcavated`, the torch lights' flicker (`fx_TorchGeneric_2`/`_3` on the swamp's `light_*_witchHut` and the cave's `light_*_Torch*`) and the Nether tunnel's scrolling tiles (`adv_theNetherTransition_tunnelTiles` on `dummy_mover_tunnelTiles`, which carries the tunnel's lava lights) are WalkAnimator idles whose random start and time scale come from the never-seeded generator 0xda3f94, as in [Q-ep105-lightning-idle-phase](Q-ep105-lightning-idle-phase.md).
The flash and flicker moments and the tunnel's offset therefore fall elsewhere in the port than in a given exe run; two fresh exe launches of one debug start agree with each other, as the generator's state follows everything drawn since launch.
Ep106's `env_everywhere_lightningEffect` is chore-timed (nested in eight cutscenes) and lines up without alignment.

**Evidence.**
Wine oracle with the port's idle phases (all of the scene's idles) set into the exe: the Ep104 courtyard flash in `cs_Enter_3` appears and fades in the same frames and place.
The Ep107 flicker's `Light Intensity` equals the port's to 1e-6 per frame, with a matching `cs_Enter_1` frame.
The other way round, the exe's idle times set into the port one frame before the checkpoint: the swamp's two witch-hut lights and the cave's eight torch lights take the exe's Dimmer, Wrap Around and Color Correction to 1e-4, and with the tunnel loop at the exe's 1.0573 s (the port's run had it at 0.857, advancing at a random 0.973×) the 22 tunnel and scene lights sit where the exe's do to 1e-4 m, not 64.8 m apart (`$MCSM_DATA/evidence/s1open2/flicker/`).
Ep106's parlor `cs_Enter_32` lightning matches with light values within 2e-3.

**Patch idea.**
As [Q-ep105-lightning-idle-phase](Q-ep105-lightning-idle-phase.md): a deterministic seed for idle phases, or emulating 0xda3f94's draws.
