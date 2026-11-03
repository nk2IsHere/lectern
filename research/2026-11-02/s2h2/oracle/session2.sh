#!/bin/zsh
# Oracle session 2 (state2.gdb: light structs 0x60 bytes, falloff
# tables, probe set outputs):
#   P  adv_caveWonders (Ep201 "Cave Wonders", 5 s in): 3 frames as loaded,
#      then every Moveable light's EnvLight - Enlighten Intensity 0 -> 1, 4 frames
#   D  adv_rivalTown: light_SKY_horizonSpot (Moveable spot) Enlighten 0 -> 1, 3 frames
# Run from the Mac: data/work/coordinator/winelock.sh --s2 <name> <this script>; needs $MCSM_WS_HOST and $MCSM_WS_ROOT
D=${0:A:h}
REPO=${D:h:h:h:h}
cd $REPO
source tools/toolchain/env.sh >/dev/null 2>&1
H=(dart tools/oracle/harness.dart)
W=$MCSM_WS_ROOT/agents/${S2GDB_AGENT:-s2h2}
O=${MCSM_DATA:-$REPO/data}/evidence/s2h2/oracle
mkdir -p $O
scp -q $D/s2gdb.sh $D/state2.gdb $MCSM_WS_HOST:$W/ || exit 1
run() {
  local name=$1 frames=$2 lua=$3
  ssh $MCSM_WS_HOST "rm -rf $W/out-$name $W/gdb.log; mkdir -p $W/out-$name; cd $W && MCSM_WS_ROOT=$MCSM_WS_ROOT ./s2gdb.sh state2.gdb 600 $W/out-$name $frames" > $O/$name.gdb.out 2>&1 &
  local gpid=$!
  for i in {1..60}; do ssh $MCSM_WS_HOST "grep -q 'Breakpoint 6 at' $W/gdb.log 2>/dev/null" && break; sleep 2; done
  sleep 2
  [[ -n $lua ]] && $H lua "$lua" >> $O/$name.lua.txt
  $H --timeout=600 step $((frames + 1)) 0.0333333
  wait $gpid
  mkdir -p $O/$name
  scp -q "$MCSM_WS_HOST:$W/out-$name/*" $O/$name/
  scp -q $MCSM_WS_HOST:$W/gdb.log $O/$name/gdb.log
  ssh $MCSM_WS_HOST "rm -rf $W/out-$name"
}
MOVEABLE='local n = 0
for _, a in pairs(SceneGetAgents("adv_caveWonders.scene") or {}) do
  local p = AgentGetProperties(a)
  if PropertyExists(p, "EnvLight - Mobility") and PropertyGet(p, "EnvLight - Mobility") == 2 and PropertyGet(p, "EnvLight - Enlighten Intensity") == 0 then
    PropertySet(p, "EnvLight - Enlighten Intensity", 1); n = n + 1
  end
end
return n'
tools/oracle/wine/season2/start.sh || exit 1
$H dt 0.0333333
if $H debug-start Minecraft201 "Cave Wonders"; then
  $H wait "SceneIsActive('adv_caveWonders.scene')" 180
  $H step 150 0.0333333
  $H pause
  run P0 3 ""
  run P1 4 "$MOVEABLE"
fi
[[ -n $SKIP_D ]] || {
$H restart
$H dt 0.0333333
if $H debug-start Minecraft201 "Rival Town"; then
  $H wait "SceneIsActive('adv_rivalTown.scene')" 180
  $H step 150 0.0333333
  $H pause
  run D 3 'AgentSetProperty("light_SKY_horizonSpot", "EnvLight - Enlighten Intensity", 1) return "spot on"'
fi
}
tools/oracle/wine/season2/stop.sh
echo done
