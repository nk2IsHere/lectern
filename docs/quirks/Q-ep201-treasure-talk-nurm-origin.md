---
id: Q-ep201-treasure-talk-nurm-origin
title: Nurm walks at the world origin, out of the shots, through the end of the night treasure room's treasure talk
where: Ep201 adv_orderHallTreasureRoomNight201, env_orderHallTreasureRoom_cs_treasureTalk_1 from 8.6 s (or 11.6 s) to its end
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Order Hall Treasure Room debug start, cs_treasureTalk_1 played from 7.8 s]
---

**Shipped behaviour.**
Nurm's blocking in `cs_treasureTalk_1` has no keys, and his last `skM1_minecraftGM_walkSlow.anm` (8.5958–13.28 s) carries targeted-blocking T keys whose rotation is (0, 0, 0, 0) and whose translation is (0, 0, −1.60) and (0, 0, 0.05).
T ∘ clip there is the walk cycle at the world origin, so Nurm walks at (0, 0, z) until the chore ends; while the earlier walk's weight still shares the mix he stands half way, at 45°, and once it is gone at the origin.
No camera of the chore looks at the origin, so he is simply not in the shots for those seconds.

**Evidence.**
Minecraft2.exe: (−14.929, 0.318) at 45° from 8.6 s, walking, then (0, 0, 2.024) at 0° from 11.7 s to the chore's end (`data/evidence/origin/oracle/a/a/frames.jsonl`); the port's same play: (−14.892, 0.348) at 45° at 8.67 s, (0, 0, 2.024) at 11.70 s (`data/evidence/origin/routes/a_talk.jsonl`).
The exe's frames of those seconds show the empty display cases, no Nurm (`data/evidence/origin/oracle/a/a/f000165.png`–`f000252.png`).
On the reporter's route (run 20261117-224834, 1754.4–1759.1 s) the port has him at the origin from 8.65 s, the earlier walk having ended at the hand-over there; the placement sweep finds him out of view in every drawn frame.

**Patch idea.**
Give the walk's T keys the blocking's rotation (Nurm's facing, about −90°) and his place, as the editor bakes them elsewhere.
The mod Original Game Fixes leaves it. No shot looks at him. A walk back into the room would need a path of its own.
