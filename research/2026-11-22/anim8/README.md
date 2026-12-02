# The owner's Ep203 and Ep205 animation notes stepped into in Minecraft2.exe

**Question.** What does Minecraft2.exe draw and place at the moments of the owner's Ep203 notes (dumps 23, 27, 30, 41, 46, 54–56) and Ep205 notes (3, 39–42), many of them inside windows of a millisecond or less between chore keys?

**Answer.** See docs/areas/s2.md (the owner's Ep203/Ep204 and Ep205 playtests) and the quirks it links.

Outputs are game-derived and stay under `$MCSM_DATA/evidence/anim8`. A capture is kept as one archive, packed after its run with `python3.14 -I research/2026-12-02/evidence/evidence_zip.py pack <out dir>`.

**Files.**

- `seek.sh`, `seek_run.txt`: a debug start of Minecraft20x that, per segment "<chore>@<T0>:<t1>,<t2>,…", runs on at 1/30 s until the chore's controller (ControllerFind, or "<agent>/<substring>" for a master cut's own controller, with `seek_ct.lua`) passes T0, then pauses and captures every frame while landing a frame on each chore time (`+n` steps n frames, past the chore's end too); run from the worktree root inside `winelock.sh --s2 <name>`. It writes its harness script into `gen/` (not kept).
  Example: `seek.sh $MCSM_DATA/evidence/anim8/oracle/x41 203 "Prison Cell Xara" env_prisonCellXara_cs_separated_1.chore@16.5:16.899,16.8996,16.9666`.
- `chore_joints.lua`, `pos_after.lua`, `arrow_rot.lua`, `seek_ct.lua`: EXTRA_EVERY Lua for it: agents' places and named joints while a chore's time is in a window ("CJ"), agents' places from a chore's end on ("GW"), the in-world QTE arrows' rotations and controller counts ("AR"), and a master cut's controller time.
- `res_probe.dart`: research/2026-11-22/anim7/res_probe.dart with several `--snap-at` times, `--slice` and `--store` for a route whose slice and save store live elsewhere (the workstation's copies), `--pos-only` and `--props=<key>;…`; copy it under `packages/mcsm_game/tool/` to run it.
- `res_jumps.py <probe out> <agent> [min]`: each frame's resources of an agent whose contribution jumps or whose clip time runs back.
- `chore_sum.py <chore.json> [agent] [--cut]`: a chore's (or its embedded master cut's) resources in brief, with their keyed values' first and last samples.
