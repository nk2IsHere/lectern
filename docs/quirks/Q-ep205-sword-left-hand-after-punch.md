---
id: Q-ep205-sword-left-hand-after-punch
title: After the snow golem punch Jesse holds his sword backwards in his left hand
where: Ep205 adv_terminalMontage, env_terminalMontage_cs_friendFightForReal_6 ("There's just one problem. You're not Jack!"), after amb_punchEvilSnowman_1
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep205 Terminal Montage - Rival debug start, amb_punchEvilSnowman_1 played and killed before cs_friendFightForReal_6's original reached 23.15 s]
---

**Shipped behaviour.**
The punch's sword clip (`obj_swordA201_skM1_action_jessePunchesGolemInABox.anm`, bound to `obj_sword_Jesse` in `amb_punchEvilSnowman_1`) keys a persistent `Scene: Location Info` (flags 0x5480000) that moves the sword from `wrist_R` to `wrist_L` at 0.4 s.
Nothing moves it back before `cs_friendFightForReal_6`, which keys no attachment and holds the sword with a right-hand local transform, so the blade points down and back from Jesse's left hand ("sword pointing backwards").
A debug start of the rival segment skips the punch, which is why the exe's earlier frame held it up and forward.

**Evidence.**
With the punch chore played for 45 frames and killed, the exe draws the enchanted iron sword in Jesse's left hand pointing back at the owner's line, as the owner's frame and the port's replay of the route do (`$MCSM_DATA/evidence/ep205i/sbs/d29_sword_exe_owner_port.png`; the exe's frames in `$MCSM_DATA/evidence/ep205i/oracle/x29c`). The port attaches it at 2324.75 s and keeps it there through 2372.9 s (`ep205i/port/d29_li.txt`).

**Patch idea.**
Attach `obj_sword_jesse` to `wrist_R` at `cs_friendFightForReal_1`'s start.
The mod Original Game Fixes corrects it.
