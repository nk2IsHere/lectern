---
id: Q-ep205-shadow-change-after-cut
title: The floor's shadow changes shape two frames after the cut to Jesse's hand
where: Ep205 adv_towerOfficeTwisted, env_towerOfficeTwisted_cs_lessonNotLearned_3 at about 10.9 s ("You guys are okay!")
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep205 Tower Office debug start, lessonNotLearned_3 from 10.0 s at 1/30 s steps]
---

**Shipped behaviour.**
At the cut to the shot over Jesse's hand the first frames show the large shadow on the floor in one shape; two frames later Jesse's arm has moved and the shadow takes another.
The shadow follows the characters' poses across the cut, which the owner saw as a shift.

**Evidence.**
The exe's frames 8270 and 8272 against the owner's two frames and the port's at 1596.48 and 1596.50 s on the owner's route: the same two shadow shapes in the same order (`$MCSM_DATA/evidence/ep205g/sbs/d8_shadow_exe_owner_main.png`; the exe's frames in `$MCSM_DATA/evidence/ep205g/oracle/t8b`). Jack's clothes differ by the debug start's keys.

**Patch idea.**
None needed.
