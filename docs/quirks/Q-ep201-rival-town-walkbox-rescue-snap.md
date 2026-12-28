---
id: Q-ep201-rival-town-walkbox-rescue-snap
title: Jesse jumps 2.5 m sideways in Rival Town's courtyard when Lluna walks past
where: Ep201 adv_rivalTown, free walk after env_rivalTown_use_distantCityscape_1
kind: faithful
added: 2026-11-18
evidence: [SRC RivalTown.lua] [LOCAL adv_rivalTown.wbox] [ORACLE2 ep201 Rival Town debug start, walk-box queries]
---

**Shipped behaviour.**
RivalTown.lua refreshes the courtyard's walk boxes while Petra and Lluna walk about: `WalkBoxesEnableAll`, then `WalkBoxesDisableAreaAroundAgent` for each of them (lines 82–91).
In navigate mode its other callback (lines 48–58) puts Jesse on the boxes when `WalkBoxesValidatePosition` fails for his place: `AgentSetWorldPos(Jesse, WalkBoxesPosOnWalkBoxes(pos, 0, "adv_rivalTown.wbox"))`.
Tri 79 of `adv_rivalTown.wbox` is a long triangle that reaches from where the distant-cityscape look leaves Jesse, (0.653, 2.023, 109.904), to within Lluna's Selectable box as she walks by (at 177.11 s one of its corners is (0.129, 0, 0.259) in her frame, inside her ±0.35 × −0.225…0.3 box), so the refresh disables it and the rescue moves Jesse 2.45 m to the nearest enabled point, (−1.552, 2.0, 110.972), in the middle of the shot (dump 5 of the 2026-11-17 playtest).

**Evidence.**
The port runs the game's own Lua: the trace at 177.11 s shows the two area calls from RivalTown.lua:90–91 and the rescue from RivalTown.lua:58, with tri 79 flagged by Lluna's area.
Minecraft2.exe's walk-box queries agree with the port's for that point (`WalkBoxesValidatePosition` true with every tri enabled, the 3-argument `WalkBoxesPosOnWalkBoxes` keeping it there; `data/evidence/jacknurm/oracle/hijack10b.log`, `e.log`).
In the Rival Town debug start Lluna disables nothing there (no area is taken from her there), so the exe's frame at the reporter's moment was not reproduced. [INF]

**Patch idea.**
Validate with the agents' areas left out, or rescue Jesse only when no tri under him is enabled before the refresh.
The mod Original Game Fixes corrects it.
