---
id: Q-ep204-magma-golem-no-hit-reaction
title: The magma golem in the Romeo challenge's first stage shows nothing when Jesse's sword hits it
where: Ep204 adv_underneathRomeoChallenge, stage 1's fight (IronGolemMagma1)
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep204 Romeo Challenge debug start, swings forced at the golem]
---

**Shipped behaviour.**
In stage 1 the golem's damaged function is the scene's `UnderneathRomeoChallenge_Stage1Damaged`, which never damages it: the first hit runs `logic_combatStage1_firstHit`, and every later one runs `CombatPlayer_Damaged` on Jesse with the golem's own weapon.
So a sword hit on the golem plays no hit sound, flash, damage splash, hit reaction or knockback on it, and Jesse loses a heart; only the waterfall of a pressure plate stops the golem.
The small magma cubes die on one hit, with the red damage splash.

**Evidence.**
The exe's Romeo Challenge debug start with Ep202's drive swinging at the golem whenever it is within 3 m (`research/2026-11-22/anim6/golemhit.lua`, `$MCSM_DATA/evidence/anim6/oracle/rcG`) and the port's same start and drive (`anim6/port/rcG`): the same combat functions run on both sides (the golem's damaged function 9 times in the exe, 8 in the port, the cubes' death once each), and neither ever runs a hit reaction on the golem.
Frames over one hit, the golem unchanged and Jesse's ninth heart gone, on both sides: `anim6/sbs/b2_exe_golem_hit_f4230-4245.png` (the exe), `b2_port_golem_hit_126.50-126.83.png` (the port's player), and the owner's Ep204 dump B2 beside them, `b2_golem_exe_owner_port.png` (session B, 1319.8 s).

**Patch idea.**
Play the weapon's hit effects (`weapon:PlayHitFx`) and a short flinch on the golem in `UnderneathRomeoChallenge_Stage1Damaged`, so a hit reads as a hit that the golem shrugs off.
The mod Original Game Fixes plays the hit's sound and camera shake. A flinch needs an animation that the golem does not have.
