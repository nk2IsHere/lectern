# Private look-at nodes after their look-at ends (Ep204 A2 and the look-at notes)

**Question.** Why do Lluna's hat and eyes sit off her head through the Ep204 recap's cell shots, and what does Minecraft2.exe's private look-at node (`head:procedural look`) hold once its look-at stops?

**Answer.** The exe's private node blends from its rest by its look-ats' contributions and is at rest when none drives it; the port held the last value, so Lluna's Head stayed turned 35° under Neck2 after `env_prisonCellXara_cs_tunnelTalk2_9`'s look-at at Radar, while her head mesh hangs from Neck (docs/formats/telltale/chore-mixing.md "Rotate Host Node").

Outputs are game-derived and stay under `$MCSM_DATA/evidence/anim5`.

**Files.**

- `exe_joints.sh <out dir> <debug button> <frames> <from> <to> <every> <agents and joints, Lua> [<capture every>]`, `joints_every.lua`: a Minecraft204 debug start (research/2026-11-21/ep204/run_exe.sh, Ep202's drive) logging named joints' world places and rotations (a helper agent attached to each joint in turn) and the agents' controllers every few frames; run from the worktree root inside `winelock.sh --s2 <name>`. The debug start's first frame moves by up to 100 frames from run to run, so the window is wide.
  Example: `exe_joints.sh $MCSM_DATA/evidence/anim5/oracle/poM "Previously On" 1200 1560 1720 1 '{{"Lluna",{"Neck2","Head"}}}'`.
- `res_probe.dart`: research/2026-11-22/anim4/res_probe.dart with each named joint's world rotation too (copy it under `packages/mcsm_game/tool/` to run it).
- `ac_talk.lua`: with research/2026-11-21/ep204b/alt.lua and `mkdrive.py`, Ep202's drive talks to Radar outside the Admin Cabin (`use_radarExterior_2`) instead of looking at him; the same drive JSON runs the port's `debug_run.dart` (`--script=UnderneathAdminCabin --choose=0 --end`), for Ep204 B3.
