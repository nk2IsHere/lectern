---
id: Q-ep201-sea-floor-landing-pose-snap
title: Jesse's pose snaps as the gang's landing on the sea floor ends
where: Ep201 adv_seaTempleExterior, env_seaTempleExterior_cs_seaTemple_1 at 4.167 s (skM1_action_jesseGangLandOnOceanFloor.chore)
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Exterior debug start, cs_seaTemple_1 played from 4.0 s] [LOCAL]
---

**Shipped behaviour.**
Jesse's nested landing chore holds its contribution at 1 with a stepped key from 2.569 s to its end at 4.1667 s, where it drops to 0 in one step instead of fading.
His pose jumps from the landing's last pose to his idle in one frame, in the middle of the shot.

**Evidence.**
The resource's contribution keys: 1 at 0.0001 s (linear), 1 at 2.5692 s (stepped), 0 at 4.1667 s (`env_seaTempleExterior_cs_seaTemple_1.chore`, Jesse's resource 46). [LOCAL]
Minecraft2.exe and the port place Jesse alike through the step ((−5.053, 33.574, 180.894) at 4.167 s on both; `data/evidence/origin/oracle/d6/d6/frames.jsonl`, `data/evidence/origin/routes/d6_landing.jsonl`), and the chore's own shot changes the same way across it on both (`data/evidence/origin/sbs/d2a_landing_snap_exe_main.png`, exe | main at 4.100 and 4.167 s).
The reporter's frames 15101–15102 (run 20261118-093908, 247.75–247.77 s) are the dialog's other camera on the same moment.

**Patch idea.**
Make the 2.5692 s key linear, so the landing fades out over its last 1.6 s.
The mod Original Game Fixes corrects it.
