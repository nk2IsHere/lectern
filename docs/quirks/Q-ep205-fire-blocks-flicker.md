---
id: Q-ep205-fire-blocks-flicker
title: The fire blocks on the twisted office's floor change pattern every frame
where: Ep205 adv_towerOfficeTwisted (the return), env_towerOfficeTwisted_return_cs_romeoFate_2 at about 4.9 s
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep205 Tower Office - Return debug start with the Romeo's-fate key, cs_romeoFate_2 from 4.6 s at 1/30 s steps]
---

**Shipped behaviour.**
The yellow fire tiles on the floor behind Romeo flicker: `fx_fireBlockFlames_idle` steps the material's strip value through 32 frames of `fx_mcFireLarge` a second (stepped keys, tangent mode 1), so every drawn frame shows another flame pattern.
The owner saw it as a texture moving.

**Evidence.**
The exe's frames 2707–2718 and the port's captures of the owner's route at 3016.0–3016.37 s, cropped to the same floor tiles: the pattern changes on every frame in both, by about the same amount (mean 3.2–3.9 against 1.5–4.7 grey levels a 1/30 s step), with no strip sliding (`$MCSM_DATA/evidence/ep205i/sbs/d36_fire_exe_owner_port.png`; the exe's frames in `$MCSM_DATA/evidence/ep205i/oracle/x36`).
The debug start takes the `stuckUpHere` branch unless the montage's Romeo key (`1943501e9135d953`) is set.

**Patch idea.**
None needed.
