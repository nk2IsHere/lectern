# Spiders, the magma golem's hits and the run-time skeleton rule (Ep204 B2, B7; Ep205 dumps 29, 34, 38)

**Question.** Do the owner's Ep204 notes on Xara Town's spiders (B7) and the magma golem's hits (B2) show the port leaving Minecraft2.exe, and are the owner's Ep205 dumps 29, 34 and 38 regressions of the run-time skeleton rule?

**Answer.** See docs/areas/s2.md, the owner's Ep203 and Ep204 playtests, animation and placement, and docs/quirks/Q-ep204-magma-golem-no-hit-reaction.md.

Outputs are game-derived and stay under `$MCSM_DATA/evidence/anim6`.

**Files.**

- `exe_window.sh <out dir> <debug button> <start> <frames> <capture every> <joint every> <agents and joints, Lua>` with `window_run.txt`: a Minecraft204 debug start (`EP=205`: Minecraft205's), KEYS added to the button's command, a drive (Ep202's or DRIVE), the back buffer and research/2026-11-22/anim5/joints_every.lua's joint log over a window of frames; run from the worktree root inside `winelock.sh --s2 <name>`.
  Example: `exe_window.sh $MCSM_DATA/evidence/anim6/oracle/spA "Xara Town - Return" 8100 800 2 1 '{{"Spider2",{"Root","leg1_L","knee1_L"}}}'`.
- `hitlog.lua`, `golemhit.lua`: Lua for research/2026-11-21/ep204b/mkdrive.py, the same drive on both sides: each damaged-function call with its victim, and each combat function run, with the Romeo challenge's golem swung at whenever it is within 3 m.
- `share_sweep.py <slices dir> <slice>…`: agents whose shared skeleton's run-time skeleton leaves out a joint their own meshes name.
- `res_probe.dart`: research/2026-11-22/anim5/res_probe.dart printing each agent's D3D Mesh List keys and whether the last view test drew it.
- The spider skeleton's joints are stored as symbols; brute-forced names: `Root`, `head`, `pelvis_L`/`_R`, `leg1_L`…`leg4_L`, `knee1_L`…`knee4_L`, `ankle1_L`…`ankle4_L` (and `_R`).
