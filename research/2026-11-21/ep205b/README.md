# Ep205's branches, montage and swaps against Minecraft2.exe

Question: do Ep205's other answers, the montage's later segments, the Control Center's swap into the montage, its one downstream-visibility choice and Beacon Town's light rigs play as the exe plays them?
Answer: yes after the fixes in docs/areas/s2.md "Episode 205"; the traced facts are in docs/formats/telltale/dialog-runtime.md "Downstream visibility", docs/formats/s2/bindings.md "Scene swaps" and docs/formats/telltale/engine-api/combat.md (AgentRestore of an agent Lua made).

- `run_exe.sh`, `keys_run.txt`: ep205's exe debug start (KEYS added to the button's command, a drive), from this folder.
- `mkdrive.py`: a drive (ep205's) with more Lua injected; the harness passes the drive inside single quotes, so the Lua holds none.
- `pick.lua`: the drive answers a choice by a substring of its text (`S2B_WANT`), lets a timer run out (`S2B_HOLD`), and steers and selects the final choice's peek (`S2B_PEEK`, `S2B_PEEKDIR`).
- `deflect.lua`: the drive swings at an enemy projectile a swing hits back within 3 m (the snow admin's snowballs).
- `jump.sh`: Lua for a debug start's command that creates `Debug ID` on `logic_game` (the shipped buttons' LogicSet of the missing key stores nothing), for the montage's later segments and the Control Center's montage intro.
- `swapprobe.lua`: logs the build's `Free Build - Dimensions` reads, the blocks made and each game scene start, at the Control Center's swap.
- `visprobe.txt`, `dbgprobe.txt`, `attachprobe.txt`: harness scripts: the grid choices' DlgIsObjVisible and the downstream test's type table; IsDebugBuild, a LogicSet of a missing key and the Snow Admin button; an agent made and attached mid-scene.
- `rigprobe.lua`, `rigset.lua`, `attachlog.lua`, `openattach.lua`: the light composer's rigs, their turns, their look dummies' creation, attachment and parent each frame, and attachments made inside EngineOnSceneOpenFinished.
- `frame205.sh`: research/2026-11-03/s2r/oracle/frame.sh for a Minecraft205 debug start (a RenderDoc frame dump, FRAME_PROJECT, FRAME_EVIDENCE).

Data and outputs stay in `$MCSM_DATA/evidence/ep205b`.
