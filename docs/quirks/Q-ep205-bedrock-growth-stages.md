---
id: Q-ep205-bedrock-growth-stages
title: The office's bedrock pops through its growth stages, several drawn at once
where: Ep205 adv_towerOfficeTwisted, env_towerOfficeTwisted_cs_Exit_1 from about 1 s to 8 s ("That's what I was gonna say to you--!")
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep205 Tower Office debug start, cs_Exit_1 2.2–7.0 s at 1/30 s steps]
---

**Shipped behaviour.**
`obj_bedrockSmallRightTowerOfficeTwisted` grows as five stacked meshes, `_stage1` to `_stageEnd`, which `cs_Exit_1` switches by stepped `Mesh <stem> - Visible` keys: all on by 2.29 s, all but stage 1 off at 2.63 s, back on one by one from 3.67 s, off again at 5.88 s and on one by one from 6.76 s to 7.74 s.
The chore plays as its master cut, `(Timing Edit) env_towerOfficeTwisted_cs_Exit_1.chore`, whose `Time` curve jumps its original from 2.57 s to 4.11 s in one frame, so the stages pop on and off quickly, and from 7.74 s all five stand at once in the same place.

**Evidence.**
Read every frame in the exe through `ControllerFind("env_towerOfficeTwisted_cs_Exit_1.chore")` (the original's controller, length 29 s): its time jumps from 2.567 to 4.105 s between frames 10277 and 10278, and the five values follow the keys at that time on every frame, as the port's do (`$MCSM_DATA/evidence/ep205h/oracle/b9t_stages.txt`; frames in `oracle/b9t`).
At the owner's moment (1678.1 s, 5.98 s into the cut, 7.5 s into the original) stages 1–4 are on in both; the exe's frames at 7.37 s and 7.71 s beside the owner's: `$MCSM_DATA/evidence/ep205h/sbs/d9_bedrock_exe_owner.png`, the floor `d9_floor_exe_owner.png`.

**Patch idea.**
None needed.
