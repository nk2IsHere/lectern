#!/bin/zsh
# plan_cave.sh <worktree> <ep201 slice> <out dir>: the port's Cave Wonders frame headless with every enabled
# shadowed (Shadow Type 2) point and spot light fed to Enlighten, as research/2026-11-03/s2h4/duster.sh sets the
# exe up, 8 s in; its plan carries the due duster passes. Replay it with
# `mcsm_player --plan-replay=<out dir> --slice=<ep201 slice>` (the read-backs land in <out dir>/readback/), then
# compare with cave_dusters.py.
cd $1/packages/mcsm_game || exit 1
source $1/tools/toolchain/env.sh
L='if SceneIsActive("adv_caveWonders.scene") then for _, a in pairs(SceneGetAgents("adv_caveWonders.scene") or {}) do local p = AgentGetProperties(a) if PropertyExists(p, "EnvLight - Type") and PropertyGet(p, "EnvLight - Type") < 2 and PropertyGet(p, "EnvLight - Shadow Type") == 2 and PropertyGet(p, "EnvLight - Enabled") then PropertySet(p, "EnvLight - Enlighten Intensity", 1) end end end'
exec timeout 1800 dart run tool/plan_check.dart $2 - --script=CaveWonders "--every=$L" --chore=noSuchChore --max-time=8 --dt=0.0333333 --out=$3
