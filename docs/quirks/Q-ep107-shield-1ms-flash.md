---
id: Q-ep107-shield-1ms-flash
title: A torch shield flashes visible for 1 ms, drawn whenever a frame lands inside it
where: Ep107 adv_badlandsTownConstruct, env_badlandsTownConstruct_amb_avoidChippedHarper_1 at 20.943 s
kind: faithful
added: 2026-11-02
evidence: [ORACLE ep107 env_badlandsTownConstruct_amb_avoidChippedHarper_1]
---

**Shipped behaviour.**
`obj_redstoneTowerTorchBadlandsTownConstructShieldB`'s `Runtime: Visible` keys true at 20.9425 s and false at 20.9435 s (and at 4.644/4.645 s): a 1 ms flash.
It is drawn whenever a frame lands inside it, which is likelier at high frame rates.

**Evidence.**
Wine harness: the exe shows the shield at 20.943 s and hides it at 20.900 s and 20.950 s.

**Patch idea.**
Drop visibility keys shorter than a frame.
The mod Original Game Fixes corrects it, by a rule for every chore of this kind.
