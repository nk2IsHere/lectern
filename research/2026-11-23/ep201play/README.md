# Ep201's unplayed branches against Minecraft2.exe

Question: do the parts of Ep201 no run had played (the sea temple centre's first visit and its structure choice, Beacon Town's cake and both gifts, the wooden and woollen pagodas, the pistons' hit) play as the exe plays them?
Answer: docs/areas/s2.md "Episode 201" (Branches).

- `runs.txt`: the four runs (research/2026-11-21/ep201b's format): `btW` and `btL` from the Beacon Town debug start to the tunnels, `scA` and `scB` from the sea temple centre's first-visit start to Cave of Wonders' return.
- `run.sh port|exe <id>`: the drive (research/2026-11-21/ep201b/mkdrive.py: Ep202's drive with this folder's Lua files injected) on the port (debug_run.dart's AOT bundle on the workstation, `ws_setup.sh`) or on the exe (research/2026-11-21/ep201b/run_exe.sh under the S2 Wine lock, `WINELOCK`); `cmp.sh` runs tool/oracle_events.dart on a pair.
- `bt_pistons.lua`: the pressure plate used five times first (its sequence: `_1`, `_2` three times, then `_3`, the pistons).
- `bt_wood.lua`, `bt_wool.lua`: the pagoda's station takes that pile first.
- `bt_struggle.lua`: after a pile's use the drive's station step waits for the pagoda's struggle; without it the step uses the next agent in the frame `StruggleQTE_Enter`'s struggle starts, and the exe takes either side of that race from run to run (the struggle in one run, the next agent in another; the port the agent), so the pagoda was built in neither.
- `bt_cake.lua`: only the cake and its sugar are crafted ("Give Cake"); `bt_both.lua`: Stampy and Stacy are left alone while the pie waits for the cake, and their verb is "Give Both".
- `center_climb.lua` with `center_a.lua` (the arrow tower) or `center_b.lua` (the shield wall): the four flights climbed (a path to the walk boxes' point nearest each flight's foot, then the stick toward the foot), the artifact talk at the top, then the structure taken in the talk's station.
- `lines.py <slice> <dialog>`: a dialog's choices with their texts; `chain.py <flow> <node>`: the nodes reachable from a node.
- `ws/`: the workstation's Linux player build, its headless GNOME Shell on the RTX and the capture of a run's route.

Data and outputs stay in `$MCSM_DATA/evidence/ep201play`.
