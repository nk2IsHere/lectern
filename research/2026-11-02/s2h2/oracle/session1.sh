#!/bin/zsh
# Oracle session 1: whole Enlighten state in adv_rivalTown (Ep201 debug
# start "Rival Town", 5 s in, fixed dt 1/30 s), dumped by state.gdb through
# 64-bit winedbg on the workstation. Runs:
#   A  3 frames as loaded (the sun, light_ENV_D_Key, is the only gathered light)
#   B  9 frames after the sun's EnvLight - Enlighten Intensity 1 -> 0.5 (convergence)
#   C  3 frames after light_CLD_Soluna (Moveable point, no shadow) Enlighten Intensity 0 -> 1
#   D  3 frames after light_SKY_horizonSpot (Moveable spot, no shadow) Enlighten Intensity 0 -> 1
# Run from the Mac: data/work/coordinator/winelock.sh --s2 <name> <this script>,
# with dart on the PATH. The dumps are added to the archive
# $MCSM_DATA/evidence/s2h2/oracle.zip (Python 3.14).
D=${0:A:h}
REPO=${D:h:h:h:h}
PRIV=${MCSM_PRIVATE:-$REPO/private}
. $PRIV/oracle/private_env.sh
mcsm_need MCSM_WS_HOST MCSM_WS_ROOT
cd $REPO
H=(dart $PRIV/oracle/harness.dart)
W=$MCSM_WS_ROOT/agents/${S2GDB_AGENT:-s2h2}
ZIP=${MCSM_DATA:-$REPO/data}/evidence/s2h2/oracle.zip
O=$(mktemp -d)/oracle
mkdir -p $O
WD=$MCSM_WS_ROOT/agents/winecle-s2
stop() { ssh $MCSM_WS_HOST "MCSM_WINE_INSTANCE=1 MCSM_WINE_S2_DIR=$WD $WD/bin/wine-oracle-s2.sh stop"; }
scp -q $D/s2gdb.sh $D/state.gdb $MCSM_WS_HOST:$W/ || exit 1
$H restart || exit 1
$H dt 0.0333333
$H debug-start Minecraft201 "Rival Town" || { stop; exit 1; }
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
stop
python3.14 -I $REPO/research/2026-12-02/evidence/evidence_zip.py pack $O $ZIP
echo done
