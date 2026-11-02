---
id: Q-ep104-flash-idle-phase
title: The Wither's lightning and the excavated town's flicker fall at random moments from idle starts
where: Ep104 adv_forestChasm, adv_forestCave, adv_sorenCourtyard104Destroyed; Ep107 adv_badlandsTownExcavated
kind: faithful
added: 2026-10-31
evidence: [ORACLE ep104 adv_sorenCourtyard104Destroyed cs_Enter_3]
---

**Shipped behaviour.**
The Wither's lightning flash (`fx_lightningFlashWither_idle`) and Ep107's `fx_lightFlickerBuildingChippingExcavated` are WalkAnimator idles whose random start and time scale come from the never-seeded generator 0xda3f94, as in [Q-ep105-lightning-idle-phase](Q-ep105-lightning-idle-phase.md).
The flash and flicker moments therefore fall elsewhere in the port than in a given exe run.
Ep106's `env_everywhere_lightningEffect` is chore-timed (nested in eight cutscenes) and lines up without alignment.

**Evidence.**
Wine oracle with the port's idle phases (all of the scene's idles) set into the exe: the Ep104 courtyard flash in `cs_Enter_3` appears and fades in the same frames and place.
The Ep107 flicker's `Light Intensity` equals the port's to 1e-6 per frame, with a matching `cs_Enter_1` frame.
Ep106's parlor `cs_Enter_32` lightning matches with light values within 2e-3.

**Patch idea.**
As [Q-ep105-lightning-idle-phase](Q-ep105-lightning-idle-phase.md): a deterministic seed for idle phases, or emulating 0xda3f94's draws.
