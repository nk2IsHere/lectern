---
id: Q-ep107-portal-network-missing-shot
title: The cut into the walk-and-talk skips the portal-network shot the exe can't load
where: Ep107 adv_labMesaUnderground, the cut into cs_walkAndTalkHarper_1
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep107 adv_labMesaUnderground cs_walkAndTalkHarper_1]
---

**Shipped behaviour.**
The exchange's `env_labMesaUnderground_cs_portalNetwork_16` holds S1's one unnamed class, which the exe can't load (see [Q-ep107-portal-network-chore-unloadable](Q-ep107-portal-network-chore-unloadable.md)).
After `_15` the exe plays an empty generated chore for one frame (camera at (−73.17, 4.38, −111.85)) and cuts straight to the walk-and-talk, with no shot in between.

**Evidence.**
Wine harness: the exe's camera reads the same positions at the same switch as the port's.

**Patch idea.**
Load `portalNetwork_16` (the port can read the class) to restore the authored shot and Harper's two lines.
The converted game does not hold the chore. The page of [the chore](Q-ep107-portal-network-chore-unloadable.md) has the rule that leaves it out and the change that it takes.
