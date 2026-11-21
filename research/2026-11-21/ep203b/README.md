# Ep203's hallway spider fight against Minecraft2.exe

**Question.** Why did the port's Jesse win the maze's first spider fight (from the hallway's debug start, Ep202's drive) where the exe's loses, and why did Lua-set strings read back encoded twice?

**Answer.** Three engine behaviours, each traced in the exe: StopMovingAgent takes two entries out of the moving list (a spider's leap runs on after its hit), a listed agent's finished mover leaves the list in a sweep, and a frame RenderDelay holds mixes no skeleton (the sword on Jesse's hand keeps its pose for a frame after a kill). A String key gives Lua back the bytes it wrote. See `docs/formats/telltale/engine-api/combat.md` "The moving list and StopMovingAgent", `docs/formats/s2/frame.md` "Held frames" and `docs/formats/telltale/engine-api/frame.md` "Typed values".

**Files.**
- `strprobe.txt`, `physprobe.txt` … `physprobe4.txt`: harness scripts for the S2 oracle (debug menu; run as research/2026-11-20/ep203/run_exe.sh does, with `SCRIPT=` pointing here).
- `trace.lua`, `phys.lua`, `hits.lua`, `sword.lua`: Lua injected into Ep202's drive (`$MCSM_DATA/evidence/ep202x/drive/mkdrive.py <out.json> <lua>`), each frame of the fight: places, facings, targets and attack state (TR lines), the physics calls (PHYS), the hits (HIT) and the sword's world frame and boxes (SW). The same drive runs on both sides (exe: `run_exe.sh` with `DRIVE`; port: `debug_run.dart --drive`).
- `trcmp.py <exe events.jsonl> <port log.txt> [tol] [n] [fight]`: the TR lines of both sides aligned at a fight's first frame, the first fields that differ.
