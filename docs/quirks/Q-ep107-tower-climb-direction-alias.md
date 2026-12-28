---
id: Q-ep107-tower-climb-direction-alias
title: Jesse dives toward the scene origin on the zombie tower climb through a shared direction vector
where: Ep107 adv_badlandsTownConstruct, env_badlandsTownConstruct_choredMove_climbTowerZombies_1
kind: faithful
added: 2026-11-02
evidence: [EXE 0x72e9d0]
---

**Shipped behaviour.**
Jesse dives toward the scene origin and grows across the screen for about 10 frames when the climb unpauses (chore 0.958 s), and jumps in the block crossfades (3.27–3.33 s).
Navigate.lua hands DirectControl its `mDiscreteDir` Vector by reference, so a key pressed before the climb leaves DirectControl aliased to it.
The climb's later W presses (routed to ChoredMovement, mutating that Vector in place) move DirectControl too.
DirectControl then `AgentSetPos`es Jesse to `WalkBoxesPosOnWalkBoxes(…, nil)` = (0, 0, 0) every frame (the Construct scene has no walk boxes), and the Mover blends that in wherever the climb's weight is below 1.

**Evidence.**
`WalkBoxesPosOnWalkBoxes` with nil boxes returns (0, 0, 0) [EXE 0x72e9d0].
[ORACLE ep107 climbTowerZombies_1]: the aliased Vector moves DirectControl while ChoredMovement is active; with the stale direction and the driving chore at contribution 0.5 Jesse jumps from x −18.84 to −9.42 (half-way to the origin) and back at contribution 1.

**Patch idea.**
Navigate.lua passes copies (`Vector(mDiscreteDir.x, mDiscreteDir.y, 0)`), or DirectControl skips its update while ChoredMovement is active.
The mod Original Game Fixes corrects it.
