---
id: Q-ep201-llama-use-end-off-walkboxes
title: Jesse steps a metre sideways on the first step after talking to Petra and Lluna in Rival Town
where: Ep201 adv_rivalTown, env_rivalTown_use_petraAndLluna_1 then free walk
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Rival Town debug start, walk-box queries] [EXE2 walk-animator clamp]
---

**Shipped behaviour.**
`env_rivalTown_use_petraAndLluna_1` leaves Jesse at its last blocking key, (5.976, 2.0, 107.157), which is off Rival Town's walk boxes.
Free walk clamps the player onto the walk boxes once its walk manager is active ([s2/walk-animator](../formats/s2/walk-animator.md) "Root motion"), so the first step moves him about a metre at once, to (5.068, 2.0, 107.598), the nearest point on the boxes (dump 6 of the 2026-11-17 playtest: D pressed at 256.08 s).

**Evidence.**
Minecraft2.exe's own queries for that point: `WalkBoxesValidatePosition("adv_rivalTown.wbox", …)` is false and `WalkBoxesPosOnWalkBoxes(…, 0, wb, 1)` gives (5.068, 2.000, 107.598), the port's answers too (`data/evidence/jacknurm/oracle/hijack10b.log`, the Rival Town part).

**Patch idea.**
Key the use chore's last blocking on the boxes, or path Jesse there from the key as the chore ends.
The mod Original Game Fixes corrects it.
