#!/bin/zsh
# The 30-scene sweep's oracle side: for each "<project>|<button>|<scene>"
# argument, a debug start, 90 frames, then every Moveable light of the scene
# whose EnvLight - Enlighten Intensity is 0 set to 1 (else every Moveable
# light's halved), and the s2h2 state2.gdb dumps of the next @FRAMES@ frames
# into <out>/<scene>/. Run from the Mac under the coordinator's
# winelock.sh --s2 <name> <this script> <out> <entry>…; needs $MCSM_WS_HOST
# and $MCSM_WS_ROOT. Hold the oracle for at most about 25 minutes a call.
D=${0:A:h}
REPO=${D:h:h:h}
cd $REPO
source tools/toolchain/env.sh >/dev/null 2>&1
H=(dart tools/oracle/harness.dart)
W=$MCSM_WS_ROOT/agents/${S2GDB_AGENT:-s2h4}
G=$REPO/research/2026-11-02/s2h2/oracle
O=$1; shift
FRAMES=${SWEEP_FRAMES:-5}
ssh $MCSM_WS_HOST "mkdir -p $W"
scp -q $G/s2gdb.sh $G/state2.gdb $MCSM_WS_HOST:$W/ || exit 1
change() {
  print -r -- "local s, n, all = '$1', 0, {}
for _, a in pairs(SceneGetAgents(s) or {}) do
  local p = AgentGetProperties(a)
  if PropertyExists(p, 'EnvLight - Mobility') and PropertyGet(p, 'EnvLight - Mobility') == 2 then
    all[#all + 1] = p
    if PropertyGet(p, 'EnvLight - Enlighten Intensity') == 0 then
      PropertySet(p, 'EnvLight - Enlighten Intensity', 1); n = n + 1
    end
  end
end
if n == 0 then
  for _, p in ipairs(all) do
    PropertySet(p, 'EnvLight - Enlighten Intensity', 0.5 * PropertyGet(p, 'EnvLight - Enlighten Intensity')); n = n + 1
  end
end
return n"
}
for e in "$@"; do
  p=${e%%|*}; rest=${e#*|}; b=${rest%%|*}; sc=${rest#*|}
  mkdir -p $O/$sc
  tools/oracle/wine/season2/start.sh || continue
  $H dt 0.0333333
  if ! $H --timeout=300 debug-start $p $b > $O/$sc/start.txt 2>&1; then
    tools/oracle/wine/season2/stop.sh; continue
  fi
  $H wait "SceneIsActive('$sc.scene')" 300 >> $O/$sc/start.txt 2>&1 || { tools/oracle/wine/season2/stop.sh; continue; }
  $H step 90 0.0333333 >/dev/null
  $H pause
  ssh $MCSM_WS_HOST "rm -rf $W/out-sw $W/gdb.log; mkdir -p $W/out-sw; cd $W && MCSM_WS_ROOT=$MCSM_WS_ROOT ./s2gdb.sh state2.gdb 600 $W/out-sw $FRAMES" > $O/$sc/gdb.out 2>&1 &
  gpid=$!
  for i in {1..60}; do ssh $MCSM_WS_HOST "grep -q 'Breakpoint 6 at' $W/gdb.log 2>/dev/null" && break; sleep 2; done
  sleep 2
  $H lua "$(change $sc.scene)" > $O/$sc/lua.txt
  $H --timeout=600 step $((FRAMES + 1)) 0.0333333 >/dev/null
  wait $gpid
  scp -q "$MCSM_WS_HOST:$W/out-sw/*" $O/$sc/
  scp -q $MCSM_WS_HOST:$W/gdb.log $O/$sc/gdb.log
  ssh $MCSM_WS_HOST "rm -rf $W/out-sw"
  tools/oracle/wine/season2/stop.sh
  echo "$sc done"
done
