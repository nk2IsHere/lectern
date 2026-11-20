---
id: KD-ep202-scene-open-loading-dark
title: The exe shows a scene's first frames black with the loading icon and fades them in; the port draws the new scene at once
where: Ep202 adv_beaconTownRebuilt opened from adv_beaconTownDamaged (and the hub's open after Wonderland), debug-start runs at fixed 1/30 s
size: about 28 black frames and an 8-frame fade at the harness's pace; at play speed as long as the exe's load takes
added: 2026-11-20
evidence: [ORACLE2 ep202 Beacon Town Damaged debug start, `$MCSM_DATA/evidence/ep202x/oracle/btd2`]
---

**Difference.**
Both open `adv_beaconTownRebuilt.scene` on the same frame.
For the next 28 frames the exe draws black with its loading icon at the bottom right, then fades the falling Jesse in over about 8 frames; the port draws the shot from the open on (`$MCSM_DATA/evidence/ep202x/sbs/btd_end_fade_exe_port.png`: mean levels exe 0, 9, 21 against the port's 31, 39, 34 over the first frames, equal from the eighth on).

**Why it stays.**
The black frames are the exe's background load finishing on the wall clock while the harness steps the game at a fixed 1/30 s ([s2/exe](../formats/s2/exe.md) "Background loads"); the port loads blocking, so the scene is ready when it opens.
At play speed the exe's black stretch lasts as long as its load does on that machine, so it is load speed, not game logic; the shot's chores, lines and sounds start on the same frames on both sides.

**Status.**
Not chased; a wall-clock run on the exe would give its length on a given machine.
