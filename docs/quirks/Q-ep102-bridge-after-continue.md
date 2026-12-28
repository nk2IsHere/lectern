---
id: Q-ep102-bridge-after-continue
title: After a Continue from the courtyard's first checkpoint, one bridge piece stays sunk and Jesse jumps onto water
where: Ep102 adv_ellieCourtyard (Witherstorm), env_ellieCourtyard_witherstorm_cs_theBridgeTooFar_1 7.1–9.7 s
kind: faithful
added: 2026-12-13
evidence: [EXE 0x4eed25, 0x55c660, 0x497100] [LOCAL SaveLoad.lua] [ORACLE ep102 Ellie Courtyard checkpoint load]
---

**Shipped behaviour.**
`env_ellieCourtyard.dlog`'s `Checkpoint("cs_Enter", "102_chapter2_b")` yields a frame before it saves, and by then `env_ellieCourtyard_cs_Enter_94` holds the four bridge pieces at its first keys, 9 m below their scene places (y −13.344).
The save records them as moved agents.
A Continue from that save writes each record into the agent's runtime "Scene: Location Info", which outlives scene changes.
`cs_Enter_94` then raises the pieces with its movers, which leave the runtime Location Info as it was.
When the courtyard opens again in its Witherstorm state, the Witherstorm chores key pieces A, B and D, but nothing keys C, so it comes back at the record's y −13.344 under the water.
In `cs_theBridgeTooFar_1` Jesse jumps down onto where C should be (x −38.8 to −47.9) and lands on the water.
In a playthrough without that Continue, C keeps its scene place (y −4.344).
The same checkpoint holds the lockdown windows A–H 4 m below their scene places, and no Witherstorm chore keys them [LOCAL].

**Evidence.**
The checkpoint bundle of the reported run holds C at (−42.5, −13.344, 6.5) [LOCAL owner-dumps-1213b]; SaveLoad_Checkpoint's `Yield()` before `SaveMe` [LOCAL SaveLoad.lua]; the load writes records into R at agent setup (0x4eed25) and R survives the scene change for saved agents (0x497100).
Wine oracle, "Ellie Courtyard": the checkpoint written 3 s in, loaded, `cs_Enter_94` sought past 31.5 s (C at y −4.344), then EllieInterior.lua and the Witherstorm EllieCourtyard.lua: C comes back at y −13.344. The same steps without the load bring it back at y −4.344.

**Patch idea.**
Drop location records whose agent a playing chore holds at the save, or key C in the Witherstorm courtyard's entry chore as A, B and D are.
The owner wants this patched once porting is done (2026-12-13).
The mod Original Game Fixes corrects it: the bridge and the windows lose the places of the save as the courtyard takes the dialog of the storm.
