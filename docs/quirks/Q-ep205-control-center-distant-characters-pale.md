---
id: Q-ep205-control-center-distant-characters-pale
title: Jesse, Petra and Jack on the far bridge draw pale under the bridge lights' glow
where: Ep205 adv_terminalControlCenter, env_terminalControlCenter_cs_primaryTerminal_1 at about 5.0 s
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep205 Terminal Control Center debug start, primaryTerminal_1 from 4.6 s at 1/30 s steps]
---

**Shipped behaviour.**
In the high shot over the control center the three characters walk on a bridge about 60 m from the camera; the scene's fog and the bridge's glowing lights wash them out to pale, light teal figures.

**Evidence.**
The exe's frame at the owner's chore time beside the owner's ring frame and the port's capture of the owner's route at 1832.97 s: the characters are the same pale figures in all three (`$MCSM_DATA/evidence/ep205g/sbs/d13_chars_exe_owner_main.png`, the whole frames in `d13_whole_exe_owner_main.png`; the exe's frames in `$MCSM_DATA/evidence/ep205g/oracle/c13`).
The bridge lights' glow spreads wider in the port's 1080p capture than in the exe's 720p frame; the characters' own colours do not differ.

**Patch idea.**
None needed.
