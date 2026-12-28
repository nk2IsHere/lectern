---
id: Q-ep202-recap-green-glow-snap
title: The recap's cave floor turns green in one frame as three glow lights switch on
where: Ep202 recap, adv_previouslyOnCaveWonders201, env_previouslyOn_cs_caveWonders_1 at 5.667 s (bg_caveWonders_amb_fallingSand_1 at 2.908 s)
kind: faithful
added: 2026-11-19
evidence: [ORACLE2 ep202 Previously On debug start, env_previouslyOn_cs_caveWonders_1 5.633–5.667 s] [LOCAL]
---

**Shipped behaviour.**
The recap's cave shot plays `bg_caveWonders_amb_fallingSand_1.chore` inside `env_previouslyOn_cs_caveWonders_1` (block 5.086–6.087 s, its time from 2.338 to 3.339 s).
That chore keys `EnvLight - Enabled` of `light_ENV_P_GreenGlow03`, `04` and `05` (green point lights the scene starts disabled) false at 2.558 s and true at 2.908 s, with no fade.
The three lights come on together in one frame, mid-shot, and the floor around Jesse turns from dark blue-grey to green at once.

**Evidence.**
In Minecraft2.exe from the recap's debug start at 1/30 s, the three lights read false at master-chore time 5.633 s (frame 705) and true at 5.667 s (frame 706), and the captured frames show the same jump from dark floor to green (`data/evidence/look202/oracle/r1/look202_r1/cave/`).
The port enables them on the same chore frame (frame 1147 of run 20261119-010750, t 21.666) and draws the same picture before and after (`data/evidence/look202/sbs_item1_exe_main.png`).

**Patch idea.**
Fade the three lights' intensity in over a few tenths of a second when the chore enables them.
The mod Original Game Fixes corrects it.
