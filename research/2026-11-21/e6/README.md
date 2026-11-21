# E6: the renderer draws Enlighten

**Question.** Does the port's GPU duster pass, run by the frame builder on the port's own moment shadow maps, give the exe's visibility words?

**Answer.** Yes, within about 1 % of the bits in Cave Wonders for `light_ENV_P_TunnelPoint05`, the one light that frame gives a shadow layer in both (docs/formats/s2/enlighten.md "The renderer's contract").

**Files.**
- `plan_cave.sh`: the port's frame with the duster capture's lights, headless (plan_check.dart).
- `cave_dusters.py`: its replay's read-backs against the exe dispatches of `research/2026-11-03/s2h4/duster.sh` (`$MCSM_DATA/evidence/s2h4/duster/cap3/replay`).

**Run.** `plan_cave.sh <worktree> <ep201 slice> <out>`, `mcsm_player --plan-replay=<out> --slice=<ep201 slice>`, `python3 -I cave_dusters.py <cap3 replay> <out>`.
