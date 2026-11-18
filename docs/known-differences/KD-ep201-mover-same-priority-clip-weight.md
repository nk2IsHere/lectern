---
id: KD-ep201-mover-same-priority-clip-weight
title: A clip mover shares its priority's weight with a moverless clip in Minecraft2.exe; the port gives it the whole weight
where: Ep201 adv_seaTempleInterior, env_seaTempleInterior_cs_whoRuns_2 −0.5–2.61 s (Petra's turn clip and idle clip, both priority 11)
size: Petra half way (up to 2 m) from her place in the exe, at the clip's place in the port, for the clips' 0.5 s fade
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Interior debug start, cs_whoRuns_2 played from 1.9 s]
---

**Difference.**
Petra's `skM1_petraWalkSneakTurnRight_toStandHide.anm` (with a targeted-blocking T) and `skM1_idle_petraStandAction.anm` (no mover value) both play at priority 11 with contribution 1, then fade out over 2.13–2.61 s; nothing else of the chore drives her Mover.
Minecraft2.exe holds her half way between her place before the chore and T ∘ clip ((3.293, −7.614, 0.281) at 1.9 s, the mean of the port's (4.049, −14.988, −105.875) and her place (2.549, −0.239, 106.463)), the port at T ∘ clip itself; from 2.63 s both stand at (2.327, −0.239, 105.745).
So on the reporter's route (run 20261118-135501, 129.2–129.4 s) the port's slide back to her place as the clips fade is about twice the exe's, 3.9 m instead of about 2 (dump 2, `Q-ep201-who-runs-petra-slide`).

**Evidence.**
`data/evidence/origin/oracle/d7/d7/frames.jsonl` (exe), `data/evidence/origin/routes/d7_petra.port.txt` (port, the same play).
Not traced: which entries Minecraft2.exe's Mover counts in a priority's weight; the halving fits a clip without a mover value counting in its priority's total.

**Status.**
Open: a rule of the chore engine's mover mix, to trace on Minecraft2.exe before changing (GameApp.exe's trace gives the clip its own weight).
