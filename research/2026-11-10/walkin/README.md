# walkin: S2's direct control against Minecraft2.exe

**Question.** How does Minecraft2.exe walk the player from the keyboard or a stick (the new walk animator, its blend graphs, the Mover's root motion), and does the port do the same, frame by frame?

**Answer.** DirectControl.lua writes the stick's direction and speed; the walk animator drives Jesse's start, loop and stop blend graphs and steers in the loop; the clips' root motion (a derivative of their absoluteNode tracks) moves him, scaled by the walk or run speed scale, clamped onto the walk boxes with radius 0. The port matches a scripted drive within 0.1 mm and 0.02° for 352 frames, and the sea temple centre's stairs entry for all 270 frames.

**Docs.** docs/formats/s2/walk-animator.md; docs/areas/s2.md "Open items".

**Files.**
- `rec.lua`: one `WREC` line per frame (Jesse's place, forward, the walker's keys, his controllers), emitted in the exe and printed in the port.
- `drive.py <plan>`: a drive script (both sides' drive runners) that waits for the free walk, then holds the plan's stick directions and running and records each frame.
- `toward.py <x> <y> <z> [frames]`: a drive steering the stick toward a world point through the camera, as DirectControl maps it, printing game-mode changes.
- `plan2.txt`: walk, stop, 90° start, run, back, diagonal and half stick.
- `drive.sh <drive.json> <out> <name>`: the drive in the exe from a debug start (FW_START), its events fetched; `cap.sh … <frames>`: the same with the exe's frames captured from the recording's start.
- `compare.py <exe events.jsonl> <port log.txt> [--all]`: both sides' records aligned on the recording's first frame.

**Run.** `python3 drive.py plan2.txt > d.json`; the exe: `winelock.sh --s2 <name> research/2026-11-10/rest2/with_harness.sh <worktree> research/2026-11-10/walkin/drive.sh d.json <out> <vm dir>`; the port: `dart run tool/debug_run.dart <slice> --script=BeaconTown.lua "--command=LogicSet('1 - Jump To Beacontown Freewalk', true)" --out=<dir> --max=60 --drive=d.json` in `packages/mcsm_game`; then `python3 compare.py <out>/<vm dir>/events.jsonl <dir>/log.txt`. The stairs: `toward.py -8.74 6.14 -302.33 240`, FW_START="Sea Temple Int. Center", `--script=SeaTempleInteriorCenter.lua "--command=LogicSet('bEnteredSeaTempleInteriorCenter', false)"`. Outputs derive from the game: keep them under `$MCSM_DATA`.
