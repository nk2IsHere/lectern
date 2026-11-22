#!/bin/bash
# wrist_gdb.sh <out dir> <clip> <time> <time scale>: Jesse at the Ep203 Prison Office debug start plays <clip> alone
# (research/2026-11-03/s2a2/cspk2_oracle.lua) at <time>, then wrist.gdb logs the CSPK2 evaluations of that clip
# over a few frames (GDB=skeletons: every run-time skeleton posed; FRAMES: the hits to log). Run from the worktree root on the Mac under the coordinator's winelock.sh --s2 <name>.
set -uo pipefail
. tools/oracle/wine/season2/_s2.sh
H=(dart tools/oracle/harness.dart)
D=research/2026-11-22/anim3
WSA=$MCSM_WS_ROOT/agents/anim3
OUT=$1; clip=$2; t=$3; scale=$4; G=${GDB:-wrist}; FR=${FRAMES:-4}
mkdir -p $OUT
tools/oracle/wine/season2/start.sh
"${H[@]}" dt 0.0333333
"${H[@]}" debug-start Minecraft203 "Prison Office"
"${H[@]}" waitframes 400 300
"${H[@]}" pause
"${H[@]}" lua "$(cat research/2026-11-03/s2a2/cspk2_oracle.lua)"
"${H[@]}" lua "return S2A2.play('$clip', nil, false)"
"${H[@]}" step 1 0.0333333
"${H[@]}" lua "return S2A2.set($t, 0)"
# PRE: a Lua chunk run before the trace (agents made with AgentCreate to show their run-time skeletons).
[[ -n ${PRE:-} ]] && "${H[@]}" lua "$PRE" > $OUT/pre.txt
"${H[@]}" step ${PRESTEPS:-2} 0.0333333
sed "s#@SCALE@#$scale#g; s#@FRAMES@#$FR#g" $D/$G.gdb > $OUT/$G.gdb
ws "mkdir -p $WSA" && scp -q research/2026-11-21/e6/gdb_s2.sh $OUT/$G.gdb $WH:$WSA/ || exit 1
ws "rm -f $WSA/gdb.log; cd $WSA && MCSM_WINE_INSTANCE=${MCSM_WINE_INSTANCE:-1} MCSM_WINE_S2_DIR=$WD MCSM_WS_ROOT=$MCSM_WS_ROOT ./gdb_s2.sh $G.gdb 300 $WSA/out" > $OUT/gdb.out 2>&1 &
gpid=$!
for _ in $(seq 1 60); do ws "grep -q 'Breakpoint 1 at' $WSA/gdb.log 2>/dev/null" && break; sleep 2; done
for _ in $(seq 1 40); do
  kill -0 $gpid 2>/dev/null || break
  "${H[@]}" --timeout=120 step 1 0.0333333 > /dev/null || break
done
wait $gpid
scp -q $WH:$WSA/gdb.log $OUT/gdb.log
"${H[@]}" lua "return S2A2.read()" > $OUT/read.txt
echo done
