#!/bin/bash
# joints_oracle.sh <out.txt> <clip> <time> <prop>…: at the Ep203 Prison Office debug start, makes one agent per
# prop in front of the camera, plays <clip> alone on each at <time> and logs the local rotations of the wrists,
# heels and elbows (joints_oracle.lua) after the agents have been in view for a while. Run from the worktree
# root under the coordinator's winelock.sh --s2 <name>.
set -uo pipefail
H=(dart tools/oracle/harness.dart)
out=$1; clip=$2; t=$3; shift 3; : > $out
D=research/2026-11-22/anim3
tools/oracle/wine/season2/start.sh
"${H[@]}" dt 0.0333333
"${H[@]}" debug-start Minecraft203 "Prison Office"
"${H[@]}" waitframes 400 300
"${H[@]}" pause
"${H[@]}" lua "$(cat $D/joints_oracle.lua)"
i=0
for prop in "$@"; do
  i=$((i + 1))
  echo "make a3_$i $prop: $("${H[@]}" lua "return A3.make('a3_$i', '$prop', $i)")" >> $out
done
"${H[@]}" step 60 0.0333333 > /dev/null
P='{{"wrist_R","elbow_R"},{"wrist_L","elbow_L"},{"elbow_R","arm_R"},{"heel_L","ankle_L"},{"heel_R","ankle_R"}}'
for k in $(seq 1 $i); do
  "${H[@]}" lua "return A3.play('a3_$k', '$clip', $t)" > /dev/null
done
for rep in 1 2; do
  "${H[@]}" step 8 0.0333333 > /dev/null
  for k in $(seq 1 $i); do
    "${H[@]}" lua "return A3.read('a3_$k', $P)" >> $out
  done
done
