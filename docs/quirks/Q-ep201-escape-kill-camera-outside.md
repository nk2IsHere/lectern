---
id: Q-ep201-escape-kill-camera-outside
title: The camera shows the dark outside of the sea temple for most of a second when Jesse's first soldier kill starts
where: Ep201 adv_seaTempleInteriorCenter, the escape's prismarine fight, env_seaTempleInterior_escape_amb_jesseKillsSoldierFirst_2 0–0.88 s
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Int. Escape debug start, the kill chore played on the combat anchor]
---

**Shipped behaviour.**
The kill chore attaches `cam_cutsceneChore` to `obj_Prismarine SoldiersCombat_combatAnchor` at 0.0039 s with an initial local transform about 340 m out (297.9, −16.6, 172.6), and the camera's blocking has its first key only at 0.8812 s.
Until then the camera stands far outside the temple's walls, so the first 0.88 s of the kill (behind the cut's RenderDelay hold, about a quarter of it) draws the dark water and the temple's back faces.

**Evidence.**
From the escape's debug start, with the combat anchor made as CombatCharacter.lua makes it (at the soldier's place, 90.45°) and the kill chore played from 0.2 s, Minecraft2.exe puts the camera at (−172.404, 30.206, −347.910) at 0.233 s and keeps it within 2 cm of there to 0.833 s, then moves it with the blocking (`data/evidence/origin/oracle/d2/d2/frames.jsonl`); the port's same play gives (−172.399, 30.211, −347.916) (`data/evidence/origin/routes/d2_kill.port.txt`).
The exe's frames there show the same dark outside as the reporter's frame 77980: `data/evidence/origin/sbs/d14_kill_camera_exe_main.png` (exe | main).
The reporter's fight could not be replayed to this kill (the combat diverges in replays), so the moment is compared through the isolated play.

**Patch idea.**
Hold the camera's first blocking key from the chore's start (move the 0.8812 s key to 0), or key the attach's initial transform at the first key's place.
The mod Original Game Fixes leaves it. The isolated play has the same view when the camera's first key counts from the start. No replay reaches this kill.
