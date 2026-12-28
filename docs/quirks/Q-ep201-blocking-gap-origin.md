---
id: Q-ep201-blocking-gap-origin
title: Characters drop toward the world origin, out of the shot, where a chore's blocking stops and nothing else places them
where: Ep201 adv_seaTempleInteriorCenter env_seaTempleInterior_center_use_runes_1 at 29.57–29.85 s (Nurm); adv_rivalTownTreasureRoom env_rivalTownTreasureRoom_amb_fightBranch_1 from 4.27 s (BodyguardB) and cs_lastTalk_1 (BodyguardC)
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Int. Escape and Rival Town Treasure Room debug starts, the chores played alone]
---

**Shipped behaviour.**
In these chores a character's blocking contribution steps to 0, or an in-place run clip takes over under a targeted-blocking T with no keys, while nothing else of the chore places the character.
The Mover's absolute mix then carries the clip's place at its parent's origin, the world origin here, and the character stands half way between its place and the origin (or at the origin, as the reporters' routes have it), tens or hundreds of metres from the shot, until the next key places it again.
Nurm is gone from the runes shot for nine frames; BodyguardB runs in place near the origin for 1.4 s of the fight.

**Evidence.**
Nurm, `use_runes_1` over `lowestLevelEveryonePosition03`: Minecraft2.exe (−3.245, 17.994, −322.937) at 29.567 s, (9.116, 10.493, −160.745) from 29.6 s, (−2.451, 17.994, −323.389) at 29.867 s (`data/evidence/origin/oracle/d1/d1/frames.jsonl`); the port's same play (9.118, 10.493, −160.663) at 29.6 s (`data/evidence/origin/routes/d_runes.jsonl`).
BodyguardB, `amb_fightBranch_1` from 4.1 s: Minecraft2.exe (31.031, 3.006, −66.821) at 4.267 s, (14.147, 1.503, −32.534) at 4.333 s (`data/evidence/origin/oracle/h/h/frames.jsonl`); the port's same play gives the same places (`data/evidence/origin/routes/h_bodyguard.port.txt`).
The placement sweep finds them on the reporters' routes: Nurm at 1140.81 s of run 20261118-135501, BodyguardB at 578.79 s and BodyguardC at 638.45 s of run 20261117-224834.

**Patch idea.**
Key the blocking contribution back to 1 (or give the run clip's T its key) until the next placing key.
The mod Original Game Fixes corrects it.
