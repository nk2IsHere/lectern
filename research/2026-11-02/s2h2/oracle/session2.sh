#!/bin/zsh
# Oracle session 2 (state2.gdb: light structs 0x60 bytes, falloff
# tables, probe set outputs):
#   P  adv_caveWonders (Ep201 "Cave Wonders", 5 s in): 3 frames as loaded,
#      then every Moveable light's EnvLight - Enlighten Intensity 0 -> 1, 4 frames
#   D  adv_rivalTown: light_SKY_horizonSpot (Moveable spot) Enlighten 0 -> 1, 3 frames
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
$H restart || exit 1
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
stop
python3.14 -I $REPO/research/2026-12-02/evidence/evidence_zip.py pack $O $ZIP
echo done
