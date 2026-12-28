---
id: Q-ep203-diamond-tower-horizon-off
title: The diamond tower is pale pink, not gold, when the maze's first visit has played
where: Ep203 adv_prisonMaze (the tower), env_prisonMaze_tower_cs_diamondTower_1 from its start (12.8 s in the wide shot)
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep203 Prison Maze and Prison Maze - Tower debug starts, cs_diamondTower_1 12.8 s]
---

**Shipped behaviour.**
The tower's gold comes from one light, the spot `light_ENV_S_horizon` (colour (0.87, 0.55, 0.15), intensity 66, radius 387, 300 m away on the horizon).
The maze's first visit turns it off: `env_prisonMaze_cs_Enter_1` keys its `EnvLight - Enabled` false (one key at 24.99 s, so from the chore's start), and `cs_lookStairs_2` keys it true at 5.51 s and false again at 8.1 s.
Nothing turns it back on, and the scene keeps its agents' properties when it is entered again ([s2/bindings](../formats/s2/bindings.md)), so on the return the tower is lit only by the maze's other lights and stands pale pink under the red sky.

**Evidence.**
Minecraft2.exe with `light_ENV_S_horizon`'s intensity set to 0 at 12.8 s draws the tower pale pink; with `light_ENV_S_towerKey01`, `light_ENV_D_Key` or the four `light_ENV_S_buildingTop` spots at 0 the gold stays (`data/evidence/look4/oracle/tower2`, `tower3`).
Minecraft2.exe from the Prison Maze debug start, `cs_Enter_1` played past 2 s (the light reads false and stays false after the chore), then the maze re-entered through the game's `Game_EndScene("PrisonMaze")` with the tower's logic and `cs_diamondTower` jumped to: the tower is pale pink at 12.8 s, as on the owner's frame (`data/evidence/look4/sbs/ep203_tower_exe_debug_exe_return_owner.png`; `oracle/tower_return.txt`, `horizon.txt`).
Only the Prison Maze - Tower debug start, which never plays the first visit, shows the gold, in the exe and the port alike (`data/evidence/look4/sbs/ep203_tower_horizon_exe_port_exeoff.png`).

**Patch idea.**
Enable `light_ENV_S_horizon` again when the tower dialog starts (or drop `cs_Enter_1`'s and `cs_lookStairs_2`'s last false key).
The mod Original Game Fixes corrects it.
