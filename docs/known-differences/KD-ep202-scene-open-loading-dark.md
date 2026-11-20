---
id: KD-ep202-scene-open-loading-dark
title: The exe shows a scene's first frames black with the loading icon, opens the end-of-episode stats later and checks for content after Next Time On; the port draws at once
where: Ep202 adv_beaconTownRebuilt opened from adv_beaconTownDamaged (and the hub's open after Wonderland); Next Time On's stats and the main menu after it; debug-start runs at fixed 1/30 s
size: about 28 black frames and an 8-frame fade at a scene's open; 32 frames before the stats; about 60 frames of the content check; at play speed as long as the exe's load or check takes
added: 2026-11-20
evidence: [ORACLE2 ep202 Beacon Town Damaged debug start, `$MCSM_DATA/evidence/ep202x/oracle/btd2`] [ORACLE2 ep202 Wonderland Spire debug start played into Next Time On, `$MCSM_DATA/evidence/ep202x/oracle/ntsp`]
---

**Difference.**
Both open `adv_beaconTownRebuilt.scene` on the same frame.
For the next 28 frames the exe draws black with its loading icon at the bottom right, then fades the falling Jesse in over about 8 frames; the port draws the shot from the open on (`$MCSM_DATA/evidence/ep202x/sbs/btd_end_fade_exe_port.png`: mean levels exe 0, 9, 21 against the port's 31, 39, 34 over the first frames, equal from the eighth on).

In Next Time On, Menu_EndEpisode.lua's `ChorePlayAndWait("ui_stats_endOfEpisode.chore")` (0.15 s) returns 40 frames after its start in the exe and 7 in the port, so the stats, the closing credits and everything after them come 32 frames later in the exe; the credits then run the same 7,202 frames on both sides and the trailer's 924 frames match picture for picture (`$MCSM_DATA/evidence/ep202x/sheets/ntsp_*.png`, mean differences under 1).
After the trailer the exe draws black with "Checking for latest content" before its main menu fades in; the port goes to the main menu at once.

**Why it stays.**
The black frames are the exe's background load finishing on the wall clock while the harness steps the game at a fixed 1/30 s ([s2/exe](../formats/s2/exe.md) "Background loads"); the port loads blocking, so the scene is ready when it opens.
The stats wait and the content check are online: the exe, finding a network, shows "Updating content / Getting latest game stats from server" for those 32 frames and the online stats cube ("Refresh to download the latest choices", with Refresh) over the credits, then "Checking for latest content" after the trailer; the port answers offline by design and shows the offline notice at once ([Q-ui-stats-offline](../quirks/Q-ui-stats-offline.md); `$MCSM_DATA/evidence/ep202x/sheets/ntsp_credits.png`).
At play speed these last as long as the load or the check does on that machine, so they are load speed and the network, not game logic; the shots' chores, lines and sounds start on the same frames on both sides.

**Status.**
Not chased; a wall-clock run on the exe would give their lengths on a given machine.
