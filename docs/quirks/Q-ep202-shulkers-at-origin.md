---
id: Q-ep202-shulkers-at-origin
title: Three of Ride C's shulkers stand at the world origin after their chores
where: Ep202 adv_wonderlandRideC, skM0_shulkerSnow04 and 05 from the end of env_wonderlandRideC_action_cs_shulkerRoom_4/5, skM0_shulkerSnow03 from the end of cs_pressurePlate_1, to the scene's end
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep202 Wonderland Ride C - Action debug start] [LOCAL]
---

**Shipped behaviour.**
The chores place each shulker with a transient blocking `absoluteNode` (flags 0x4100100) and play `skM0_shulkerSnowClosed_toOpenTop.anm` on it, whose one persistent `absoluteNode` key (flags 0x4080000) is the identity.
That clip mover enters the Mover's anchor unwrapped (no targeted blocking on its resource), so the anchor becomes the scene root's origin; the transient blocking lies over it while the chore plays, and when the chore ends the node returns to the anchor ([chore-values](../formats/telltale/chore-values.md) "Transient movers", "Unwrapped clip movers stay absolute").
The shulkers stay drawn at (0, 0, 0), 57–69 m from their scene entries (the port's sweep has the origin inside some frames' view); `skM0_shulkerSnow01`, which plays no such clip, stays put.
The placement sweep flags them as drawn at the origin (1,107 frames of the recorded new game, 3935.6–4057.3 s).

**Evidence.**
In Minecraft2.exe, from the debug start, `skM0_shulkerSnow04` and `05` are at (0, 0, 0) and not hidden from the station after `cs_shulkerRoom_4` (frame 5140), and `skM0_shulkerSnow03` goes from its chore's (10.5, 0, −36.5) to (0, 0, 0) when `cs_pressurePlate_1` ends (frame 5910), as in the port (`data/evidence/ep202/oracle/ridec_shulkers_late.txt`, `oracle/rc2`; the port's `shulk/track.txt`, `shulk2/track.txt`).

**Patch idea.**
None: the exe draws them there too. A mod could hide them at their chores' ends.
The mod Original Game Fixes corrects it.
