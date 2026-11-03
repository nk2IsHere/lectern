#!/bin/zsh
# A gdb script ($S2H4_GDB, default mat.gdb: the material changes queued on
# Enlighten at a scene's load) over an Ep201 debug start; run from the Mac under the coordinator's
# winelock.sh --s2 <name> <this script> <debug start> <scene> <out dir>;
# needs $MCSM_WS_HOST and $MCSM_WS_ROOT.
D=${0:A:h}
REPO=${D:h:h:h}
cd $REPO
source tools/toolchain/env.sh >/dev/null 2>&1
H=(dart tools/oracle/harness.dart)
W=$MCSM_WS_ROOT/agents/${S2GDB_AGENT:-s2h4}
start=$1 scene=$2 O=$3
mkdir -p $O
ssh $MCSM_WS_HOST "mkdir -p $W"
G=${S2H4_GDB:-mat.gdb}
scp -q $REPO/research/2026-11-02/s2h2/oracle/s2gdb.sh $D/$G $MCSM_WS_HOST:$W/ || exit 1
tools/oracle/wine/season2/start.sh || exit 1
$H dt 0.0333333
ssh $MCSM_WS_HOST "rm -rf $W/gdb.log $W/out; mkdir -p $W/out; cd $W && MCSM_WS_ROOT=$MCSM_WS_ROOT ./s2gdb.sh $G 1200 $W/out ${MAT_FRAMES:-40}" > $O/${G%.gdb}.gdb.out 2>&1 &
gpid=$!
for i in {1..60}; do ssh $MCSM_WS_HOST "grep -q 'Breakpoint 1 at' $W/gdb.log 2>/dev/null" && break; sleep 2; done
$H debug-start Minecraft201 "$start" || { tools/oracle/wine/season2/stop.sh; exit 1; }
$H wait "SceneIsActive('$scene')" 300
[[ -n $S2H4_LUA ]] && $H lua "$S2H4_LUA" > $O/lua.txt
$H --timeout=600 step ${MAT_STEPS:-60} 0.0333333
wait $gpid
scp -q $MCSM_WS_HOST:$W/gdb.log $O/${G%.gdb}.log
scp -q "$MCSM_WS_HOST:$W/out/*" $O/ 2>/dev/null
$H lua 'return GetFrameNumber(), GetTotalTime()' > $O/end.txt
tools/oracle/wine/season2/stop.sh
echo done
