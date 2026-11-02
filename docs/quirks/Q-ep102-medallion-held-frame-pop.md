---
id: Q-ep102-medallion-held-frame-pop
title: The Order medallion jumps to Magnus's other side for one held, undrawn frame at chore switches
where: Ep102 adv_magnusInterior, the trap and Magnus talk (cs_triggerTrap_*, cs_Enter_2/8, cs_magnusStory_3)
kind: faithful
added: 2026-10-30
evidence: [ORACLE ep102 cs_triggerTrap]
---

**Shipped behaviour.**
At each chore switch `obj_medallionOrder` shows, for one frame, R's placement (captured when the previous transient-Location-Info chore played), turned about 180° and mirrored to Magnus's other side.
The pop frames fall in RenderDelay holds, so they are never drawn.

**Evidence.**
Wine oracle on the Axel branch via `cs_triggerTrap`: one-frame jumps at a dozen chore switches of one exe run, and the exe frames around them identical (held).
Magnus-local values match the port's within ~1 cm at `cs_Enter_2` and `cs_magnusStory_3`.

**Patch idea.**
As [Q-ep101-montage-held-frame-pop](Q-ep101-montage-held-frame-pop.md).
