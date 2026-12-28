---
id: Q-ep203-mine-gate-snap
title: The zombie mine's right gate jumps half a metre shut as the run cutscene starts
where: Ep203 adv_prisonZombieMine, env_prisonZombieMine_cs_run_1 at 0.16 s
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep203 the zombie mine's debug start, cs_run_1]
---

**Shipped behaviour.**
`cs_run_1` opens on the gates, and `obj_doorBPrisonZombieMine` stands at its anchor until its `obj_block_moveForwardOneBlock` clip starts at 0.162 s.
The clip's first frame under its targeted blocking T is 0.5 m from there, so the gate jumps shut and then slides open one block, then another.
Minecraft2.exe does the same: with the chore played at the mine's debug start, the gate stands at z 1.500 through 0.133 s and at 0.995 from 0.167 s.

**Evidence.**
The exe's door places every frame of the chore's first 1.6 s (`$MCSM_DATA/evidence/anim2/oracle/drW`; that run's camera is the debug start's, not the cutscene's); the owner's Ep203 dump 36 and a capture of the owner's route on the fix build show the same two frames (`sbs/r3_36_doors_exe_owner_fix.png`).

**Patch idea.**
Start the gate's clip at 0 s, or key its blocking to the clip's first frame.
The mod Original Game Fixes corrects it.
