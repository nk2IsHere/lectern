---
id: Q-ep202-brick-near-origin-jackandvos
title: A prismarine brick shows near the world origin for five frames as Vos sets it down
where: Ep202 adv_beaconTownRebuilt, env_beaconTownRebuilt_cs_jackAndVos_8 at about 22.4 s (obj_blockPrismarineBricksA02)
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep202 Beacon Town Rebuilt debug start, Dialog_Run of cs_jackAndVos] [LOCAL]
---

**Shipped behaviour.**
`cs_jackAndVos_1` plays Crafting.lua's `skM1_craftingBottomLeft.chore` on `obj_blockPrismarineBricksA02`; its persistent clip key attaches the brick to `obj_logicalCraftingBottomLeft`, a crafting slot Beacon Town Rebuilt does not have, so the Location Info callback detaches the brick at that key's local transform ([properties](../formats/telltale/engine-api/properties.md) "Engine key callbacks from agent setup").
In `cs_jackAndVos_8` a transient Location Info attaches the brick to Vos and detaches it at its place on the build (22.42 s); as Vos lets go, the brick stands at (0.14, −0.05, 0.26), near the world origin and drawn, for five frames, then at (−104.48, 1.08, 4.49).
The placement sweep flags it as a jump and a reattach (1112.30–1112.47 s of the recorded new game).

**Evidence.**
In Minecraft2.exe, with `cs_jackAndVos` run by `Dialog_Run` from the debug start, the brick reads (0.14, −0.05, 0.26) with no parent for frames 2408–2412 of the node, then (−104.48, 1.08, 4.49), the port's values to the centimetre (`data/evidence/ep202/oracle/brick_jackvos.txt`, `oracle/bj1`).

**Patch idea.**
None: the exe shows the same five frames.
The mod Original Game Fixes corrects it.
