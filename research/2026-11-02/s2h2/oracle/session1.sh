#!/bin/zsh
# Oracle session 1: whole Enlighten state in adv_rivalTown (Ep201 debug
# start "Rival Town", 5 s in, fixed dt 1/30 s), dumped by state.gdb through
# 64-bit winedbg on the workstation. Runs:
#   A  3 frames as loaded (the sun, light_ENV_D_Key, is the only gathered light)
#   B  9 frames after the sun's EnvLight - Enlighten Intensity 1 -> 0.5 (convergence)
#   C  3 frames after light_CLD_Soluna (Moveable point, no shadow) Enlighten Intensity 0 -> 1
#   D  3 frames after light_SKY_horizonSpot (Moveable spot, no shadow) Enlighten Intensity 0 -> 1
# Run from the Mac: data/work/coordinator/winelock.sh --s2 <name> <this script>; needs $MCSM_WS_HOST and $MCSM_WS_ROOT
D=${0:A:h}
REPO=${D:h:h:h:h}
cd $REPO
source tools/toolchain/env.sh >/dev/null 2>&1
H=(dart tools/oracle/harness.dart)
W=$MCSM_WS_ROOT/agents/${S2GDB_AGENT:-s2h2}
O=${MCSM_DATA:-$REPO/data}/evidence/s2h2/oracle
mkdir -p $O
scp -q $D/s2gdb.sh $D/state.gdb $MCSM_WS_HOST:$W/ || exit 1
tools/oracle/wine/season2/start.sh || exit 1
$H dt 0.0333333
$H debug-start Minecraft201 "Rival Town" || { tools/oracle/wine/season2/stop.sh; exit 1; }
$H wait "SceneIsActive('adv_rivalTown.scene')" 180
$H step 150 0.0333333
$H pause
$H lua 'return GetFrameNumber(), GetTotalTime()' > $O/start.txt
run() {
  local name=$1 frames=$2 lua=$3
  ssh $MCSM_WS_HOST "rm -rf $W/out-$name $W/gdb.log; mkdir -p $W/out-$name; cd $W && MCSM_WS_ROOT=$MCSM_WS_ROOT ./s2gdb.sh state.gdb 600 $W/out-$name $frames" > $O/$name.gdb.out 2>&1 &
  local gpid=$!
  for i in {1..60}; do ssh $MCSM_WS_HOST "grep -q 'Breakpoint 5 at' $W/gdb.log 2>/dev/null" && break; sleep 2; done
  sleep 2
  [[ -n $lua ]] && $H lua "$lua" >> $O/$name.lua.txt
  $H --timeout=600 step $((frames + 1)) 0.0333333
  wait $gpid
  mkdir -p $O/$name
  scp -q "$MCSM_WS_HOST:$W/out-$name/*" $O/$name/
  scp -q $MCSM_WS_HOST:$W/gdb.log $O/$name/gdb.log
  ssh $MCSM_WS_HOST "rm -rf $W/out-$name"
}
run A 3 ""
run B 9 'AgentSetProperty("light_ENV_D_Key", "EnvLight - Enlighten Intensity", 0.5) return "sun 0.5"'
run C 3 'AgentSetProperty("light_CLD_Soluna", "EnvLight - Enlighten Intensity", 1) return "point on"'
run D 3 'AgentSetProperty("light_SKY_horizonSpot", "EnvLight - Enlighten Intensity", 1) return "spot on"'
$H lua 'return GetFrameNumber(), GetTotalTime()' > $O/end.txt
tools/oracle/wine/season2/stop.sh
echo done
