---
id: Q-ep201-structure-block-scale
title: The structure block in Jesse's hands is about half size at the end of the colossus entrance, and grows as the next scene takes over
where: Ep201 adv_seaTempleInteriorCenter, env_seaTempleInterior_escape_cs_enterColossus_1 end (19.9 s) into env_seaTempleInterior_escape_amb_useStructureBlock_1
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Int. Escape debug start, both chores played alone]
---

**Shipped behaviour.**
`cs_enterColossus_1` keys `obj_blockStructureSeaTempleA1`'s `Render Global Scale` to 0.367 and eases it to 0.517 at 18.79–18.95 s, on Jesse's right wrist; `amb_useStructureBlock_1` then shows `obj_blockStructureSeaTempleA` instead, keyed 0.75, which the property's mix gives as 0.875 from its first frame.
So the block in his hands is small at the end of the entrance and larger in the next shot.

**Evidence.**
Minecraft2.exe reads `Render Global Scale` 0.875 on `obj_blockStructureSeaTempleA` from `amb_useStructureBlock_1`'s start, hanging on Jesse at (−1.426, 19.072, −318.647) at 0.1 s (`data/evidence/origin/oracle/d4/d4/frames.jsonl`, `i1/i1`), and 0.3667 on the `A1` block at the entrance's end in the same play from 19.5 s and from 18.5 s (`j/j`, `j2/j2`); the port's same plays give the same values and places (`data/evidence/origin/routes/d4_block.jsonl`, `j_colossus.port.txt`, `j2_colossus.port.txt`).
The renderer scales a draw by `Render Global Scale` as the exe's draw buffers do ([s2/materials](../formats/s2/materials.md)).
Not compared in a picture: the reporter's frame 71052 is the entrance's last shot, which the exe's debug start does not frame (`data/evidence/origin/sbs/d11_block_exe_main.png`).

**Patch idea.**
Key both blocks' scale to the same value across the hand-over (0.875, or the entrance's 0.517 in the next chore).
The mod Original Game Fixes corrects it.
