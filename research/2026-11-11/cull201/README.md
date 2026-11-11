# Ep201 culling and camera reports against the S2 oracle

**Question.** What box does Minecraft2.exe's camera view test a character by, and does the exe draw the recap crowd, the title shot's logo and the caves' success cut where the port dropped them?

**Answer.** The view tests an agent's render object by the union of its meshes' stored boxes, fixed whatever the pose; deformable meshes skip the batch-sphere step and `Render Cull` off culls nothing (docs/formats/s2/frame.md "Which batches draw").

**Files.**
- `viewbox.gdb`: at the view loop's box test, each render object's box (+0x22c of the loop's object), sphere (+0x21c) and scale (+0x298), for the frames gdb is let run; with `../../2026-11-02/s2h1/oracle/s2gdb.sh`.
- `recap-pause.txt`: a new game paused at the recap's crowd shot (cs_Enter_16 ~48.9 s) for the gdb session; `recap-edge.txt`: every frame of that shot's right edge (cs_Enter_16 48.7–49.9 s).
- `cave-cut.txt`, `run_cut.sh`: a new game with a drive, every frame for COUNT frames from WAIT frames into a script (the caves' success cut, the title shot's logo), as `../../2026-11-10/walk/run_frames.sh` runs `frames.txt`.

**Run.** Under `winelock.sh --s2`: `harness.dart --season=2 run <script>` with the variables each script's header names; `run_cut.sh <worktree> <out> <name> <from script> <wait> <count> <picks…>` with `DRIVE=<drive.json>`.
