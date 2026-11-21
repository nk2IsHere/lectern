# Ep201's branches and two cascade looks against Minecraft2.exe

Question: do the other answers of Ep201's branch-changing choices play as the exe plays them, and do the alley's and Next Time On's key-light cascades (both scenes fit them with CS_ShadowCascades_Manual) draw as the exe's?
Answer: docs/areas/s2.md "Episode 201" (Branches) and its open items.

- `run_exe.sh`, `keys_run.txt`: an exe debug start of Minecraft201 with KEYS added to the button's command, driven by DRIVE, frames every EVERY; at the start and the end, how often the slot's event log holds each Ep201 choice the later episodes carry over (`stats0.json`, `stats.json`; the oracle slot keeps earlier runs' choices, so the difference is the run's). Run under the S2 Wine lock.
- `look_run.txt`: the same with the frames captured only after START frames (Next Time On's trailer follows the stats page and the credits).
- `mkdrive.py`: Ep202's drive with injected Lua files run each frame; the same drive JSON drives the port's `debug_run.dart`.
- `alt.lua` with a scene's file (`tr.lua`, `bt.lua`, `tu.lua`, `cwb.lua`, `os.lua`, `rt.lua`, `rs.lua`, `ms.lua`, `oh.lua`, `si.lua`): the answers to avoid, so the drive takes another answer (the generated set B); `btlast.lua`, `btmine.lua`: Beacon Town's mine, which ends its free walk, tried last; `peek_right.lua`: a peek looks Right first (Rival Town's fight, the escape's help to Jack).
- `cw.lua`: Cave of Wonders' Petra-follow trigger stands off the walk boxes and its wall block is never selectable; the drive paths to the trigger's edge and uses the block as the caves drive does.
- `wbprobe.txt`: Beacon Town's book store use position and the walk boxes' position query at several inputs, printed to nine digits (the same Lua runs in the port as a drive step).
- A logic key a dialog names only by its symbol is set in the button's command by `LogicSet(CRCToSymbol("<decimal symbol>"), value)`, which both the exe and the port take.

Data and outputs stay in `$MCSM_DATA/evidence/ep201b`.
