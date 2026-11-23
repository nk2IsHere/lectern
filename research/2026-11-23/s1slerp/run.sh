#!/bin/bash
# run.sh <out dir> : the treehouse debug start on the S1 Wine oracle at 1/30 s
# with addslerp.gdb attached (armed before the frames step) while 120 frames
# step; run it under the Wine lock from the repository root:
#   data/work/coordinator/winelock.sh <name> research/2026-11-23/s1slerp/run.sh <out>
set -euo pipefail
OUT=$1; mkdir -p "$OUT"
. tools/oracle/wine/_wine.sh
H="dart tools/oracle/harness.dart"
$H restart
$H debug-start Minecraft101 "Forest Treehouse"
$H wait "H.controller_time('Jesse', 'treeHouse_blocker.chore') ~= nil" 300
$H pause
$H seek "H.controller_time('Jesse', 'treeHouse_blocker.chore')" 4.0 0.033333335
ws "rm -f $WL/gdb-addslerp.log"
timeout -s KILL 480 tools/oracle/wine/gdb.sh research/2026-11-23/s1slerp/addslerp.gdb 420 > "$OUT/gdb.log" 2>&1 &
g=$!
for i in $(seq 1 60); do
  ws "grep -q ARMED $WL/gdb-addslerp.log 2>/dev/null" && break
  sleep 2
done
$H --timeout=400 step 120 0.033333335 || true
wait $g || true
$H resume 0 || true
ws "cat $WL/gdb-addslerp.log" > "$OUT/gdb.log" || true
grep -c '^OUT' "$OUT/gdb.log" || true
