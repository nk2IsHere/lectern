#!/bin/bash
# probe.sh <script.gdb>… : runs gdb scripts in the S2 oracle's Minecraft2.exe at the treasure-room
# frame frame.sh captures (cs_Enter_1 sought to PROBE_T, default 3.5 s, then one 1/30 s step per
# script while it is attached). Run from the repo root on the Mac:
#   data/work/coordinator/winelock.sh --s2 s2r research/2026-11-03/s2r/oracle/probe.sh gdb/camera.gdb
# Each script's output lands in data/evidence/s2r/oracle/probe/<script>.log; a script must end by
# deleting its breakpoints and detaching (research/2026-11-02/s2h1/oracle/s2gdb.sh).
set -uo pipefail
cd "$(dirname "$0")/../../../.."
R=$(pwd)
DATA=${MCSM_MAIN_DATA:-$(cd "$R/../.." && pwd)}
export PATH=$DATA/flutter/bin:$PATH PUB_CACHE=$DATA/pub-cache
. tools/oracle/wine/season2/_s2.sh
H=(dart tools/oracle/harness.dart)
S=research/2026-11-03/s2r/oracle
WSA=$MCSM_WS_ROOT/agents/s2r
OUT=$DATA/evidence/s2r/oracle/probe
DT=0.0333333
mkdir -p "$OUT"
ws "mkdir -p $WSA && $WO stop > /dev/null; $WO start" || exit 1
"${H[@]}" dt $DT
"${H[@]}" every 'code=if AgentExists("obj_bannersEllie201") and not AgentIsHidden("obj_bannersEllie201") then AgentHide("obj_bannersEllie201", true) AgentSetWorldPos("obj_bannersEllie201", Vector(0, -1000, 0)) end'
"${H[@]}" debug-start Minecraft201 "Treasure Room Intro" || { ws "$WO stop"; exit 1; }
"${H[@]}" wait "(H.controller_time('Lukas', 'cs_Enter_1') or 0) > 0" 120 || { ws "$WO stop"; exit 1; }
"${H[@]}" pause
"${H[@]}" seek "H.controller_time('Lukas', 'cs_Enter_1')" ${PROBE_T:-3.5} $DT
scp -q research/2026-11-02/s2h1/oracle/s2gdb.sh "$WH:$WSA/"
for g in "$@"; do
  name=$(basename "$g" .gdb)
  scp -q "$S/$g" "$WH:$WSA/$name.gdb"
  ws "cd $WSA && rm -rf out && S2GDB_WORK=$WSA MCSM_WS_ROOT=$MCSM_WS_ROOT timeout 200 ./s2gdb.sh $name.gdb 150 $WSA/out > s2gdb.out 2>&1" &
  gp=$!
  sleep 12
  "${H[@]}" step 1 $DT
  sleep 2
  "${H[@]}" step 1 $DT
  wait $gp
  ws "cat $WSA/gdb.log" > "$OUT/$name.log"
  ws "cd $WSA && [ -d out ] && tar cf - out" | tar xf - -C "$OUT" 2>/dev/null && rm -rf "$OUT/$name" && mv "$OUT/out" "$OUT/$name" 2>/dev/null
  tail -3 "$OUT/$name.log"
done
ws "$WO stop"
