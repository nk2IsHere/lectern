# sched201: cam_nav_180's first-entry pitch against Minecraft2.exe

**Question.** Why does the exe leave `cam_nav_180`'s vertical pan NavCam at time 0 (+4.5°) on BeaconTown's first entry in some runs, where the port settles it at 0.5 (−5.5°)?

**Answer.** Lua 5.2.3's per-state string-hash seed (`makeseed`, from `time()`) orders `mActiveCameras`; the reset thread walks it while `cam_nav_180` goes in and visits it or not by that order. With the seed pinned to the port's 0 the exe matches the port frame for frame (docs/quirks/Q-ep201-pan-camera-first-entry-pitch.md, docs/formats/s2/lua.md "Build").

**Files.**
- `nav-seed.txt`: a new game with a drive to the first entry, `luaseed` set before the menus, until cull201's c201 probe (`$MCSM_DATA/evidence/cull201/nav/bt_180log2.json`) has logged 40 frames of the camera.
- `run_nav.sh`: runs it with this worktree's harness DLL, swapped in under the S2 lock and put back.

**Run.** `winelock.sh --s2 <name> run_nav.sh <worktree> <out> <vm dir> <seed|off> <drive.json> 1 1 1 1 1 1 1 3 1 4`; `$MCSM_DATA/evidence/sched201/nav/c201.py <events.jsonl>` prints the probe's rows.
