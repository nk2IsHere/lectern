---
id: Q-ep201-statue-walk-start-snap
title: Petra and Lluna jump 0.8 m along their walk when the walk away from the llama statue starts
where: Ep201 adv_rivalTown, env_rivalTown_use_llamaStatue_1 into env_rivalTown_amb_petraWalkFromStatue_1
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Rival Town debug start, use_llamaStatue_1 played alone]
---

**Shipped behaviour.**
`env_rivalTown_use_llamaStatue_1` walks Petra and Lluna off from 9.431 s on a nested walk chore under its targeted blocking.
At 10.4997 s it keys `logic_script`'s `Script - Dialog Node` to `amb_petraWalkFromStatue`, and the ambient chore that node plays starts in that frame at priority 9910, with both agents' blocking keyed from 0.0017 s at the places the walk reaches about 0.5 s later, at the statue chore's end (11.009 s).
So both jump about 0.8 m forward in one frame, in the middle of a shot.

**Evidence.**
In the exe the ambient chore starts on the frame the statue chore reaches 10.50 s (frame 667 of `data/evidence/jacknurm/oracle/c/c/events.jsonl`, the statue chore started at frame 351, 1/30 s steps), and Lluna's next sample is on the ambient chore's blocking path, (6.396, 124.026) at its 0.233 s.
The port starts it at the same statue time and puts Lluna at the same blocking path (6.389, 123.970 at 0.267 s; `data/evidence/jacknurm/port/statue.txt`, the same order).
On the reporter's route the jump is (6.234, 125.215) → (6.441, 124.415) at 101.346 s.

**Patch idea.**
Start the ambient node at the statue chore's end, or key the ambient chore's first blocking at the walk's place at 10.5 s.
The mod Original Game Fixes corrects it.
