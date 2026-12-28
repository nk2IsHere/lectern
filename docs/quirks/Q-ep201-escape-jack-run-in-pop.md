---
id: Q-ep201-escape-jack-run-in-pop
title: Jack appears at the right edge of the shot instead of running into it as the escape starts
where: Ep201 adv_seaTempleInteriorCenter, env_seaTempleInterior_escape_cs_Enter_1 at 16.32 s ("Perhaps... they went away?")
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Int. Escape debug start, cs_Enter_1 played from 15.9 s]
---

**Shipped behaviour.**
Jack's blocking holds him out of the shot until 16.32 s, where its contribution steps to 0 and his `skM1_minecraftGMRunTurnL90_toAction.anm` starts under its targeted blocking T, 0.149 into the clip.
T ∘ clip at that time is 6 m from the blocking's place and already inside the shot's right edge, so Jack pops in there and runs on.

**Evidence.**
Minecraft2.exe: (19.953, 20.974, −322.399) at 16.300 s, (21.035, 21.007, −328.381) at 16.333 s, then about 5 m/s on (`data/evidence/origin/oracle/b/b/frames.jsonl`); the port's same play gives the same places to the millimetre (`data/evidence/origin/routes/b_escape.jsonl`).
On the reporter's route, where the chore runs from its start beside the arrow tower's blocker, the port holds him at the blocking's 8.73 s key until the hand-over and lands him at (22.024, 21.040, −333.944) at 16.349 s, 5.6 m further along than the isolated play; that context was not played in the exe.
The exe's frames show him appear at the right edge in one frame, as in the reporter's frames 69268–69269: `data/evidence/origin/sbs/d10_jack_run_in_exe_main.png` (exe 16.300, 16.333 | main 69268, 69269).

**Patch idea.**
Start the run clip earlier in its time (Time 0 instead of 0.149) or move the hand-over behind the cut at 16.0 s.
The mod Original Game Fixes corrects it.
