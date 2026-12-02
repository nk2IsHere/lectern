#!/bin/zsh
# acceptance.sh <player binary> <slice> <out dir> [frames.jsonl]: S2d's acceptance set A1 in our
# player. Captures the treasure room along the S2c branch-1 route (the debug start, 1/30 s frames)
# at each acceptance frame's chore time (cs_Enter_1's controller time, frames.jsonl's meta, carried on
# by frame number past the chore's end at the exe's fixed step; ours
# starts cs_Enter_1 at runtime 0.1333 s, the route's chore_start), with Ellie's banner hidden as the
# oracle's look.sh hides it, at the exe's 1280x800 back buffer. MCSM_S2_ROUTE takes another route
# and MCSM_S2_CHORE_START its runtime time of cs_Enter_1's start (its events.jsonl's chore_start). Then acceptance.py registers and
# pairs each frame with the exe's. Unattended and silent; run it under the heavy lock.
set -u
app=$1 slice=$2 out=$3
data=${MCSM_DATA:?set MCSM_DATA to the data root}
# The default set is look.sh's, kept in the archive s2d1/oracle/s2d1.zip. Its acc/ is
# extracted into <out>/exe_acc, the exe dir that acceptance.py then takes. Run from the repo root.
if [[ -z ${4:-} ]]; then
  mkdir -p $out
  python3.14 -I research/2026-12-02/evidence/evidence_zip.py extract \
    $data/evidence/s2d1/oracle/s2d1.zip $out/exe_zip
  rm -rf $out/exe_acc && mv $out/exe_zip/acc $out/exe_acc && rm -rf $out/exe_zip
fi
acc=${4:-$out/exe_acc/frames.jsonl}
route=${MCSM_S2_ROUTE:-$data/reference/s2c/current/branch-1/route.jsonl}
# The chore's start in our runtime minus a small epsilon, so the shot lands on the frame whose
# time first reaches it.
at=$(python3 -c "
import json,sys
fs=[json.loads(l) for l in open('$acc')]
ts=[${MCSM_S2_CHORE_START:-0.1333333}-0.0001+fs[0]['meta'][0]+(f['frame']-fs[0]['frame'])*f['fixed_dt'] for f in fs]
print(','.join('%.4f'%t for t in ts))")
mkdir -p $out
MCSM_EVERY_LUA='if AgentExists("obj_bannersEllie201") and not AgentIsHidden("obj_bannersEllie201") then AgentHide("obj_bannersEllie201", true) AgentSetWorldPos("obj_bannersEllie201", Vector(0, -1000, 0)) end' \
  timeout 3000 $app --background=on --saves=off --audio=off --slice=$slice --route=$route \
  --capture=$out --size=1280x800 --at=$at > $out/capture.log 2>&1
echo "capture exit $?; $(ls $out/frame_*.png 2>/dev/null | wc -l) frames"
