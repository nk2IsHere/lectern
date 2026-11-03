#!/bin/zsh
# Samples Jesse's bones in Minecraft2.exe under clips played alone (body
# skM1_action_jesseSpinAttackKillsZombieWithSword with face jesse_face_moodAngryA, plain and
# mirrored) at fixed controller times; one JSON line per sample to $1.
# Run from the worktree root inside the S2 Wine lock (it restarts the game):
#   winelock.sh --s2 <name> research/2026-11-03/s2a2/cspk2_oracle.sh <out>
set -e
H=(dart tools/oracle/harness.dart)
out=$1; : > $out
D=${0:A:h}
tools/oracle/wine/season2/start.sh
$H dt 0.0333333
$H debug-start Minecraft201 "Treasure Room Intro"
$H wait "(H.controller_time('Lukas', 'cs_Enter_1') or 0) > 0" 120
$H pause
$H lua "$(cat $D/cspk2_oracle.lua)"
for mirrored in false true; do
  $H lua "return S2A2.play('skM1_action_jesseSpinAttackKillsZombieWithSword.anm', 'jesse_face_moodAngryA.anm', $mirrored)"
  $H step 1 0.0333333
  for tb tf in 0.5 0.1  1.3 0.2  2.0 0.3  2.59 0.33; do
    $H lua "return S2A2.set($tb, $tf)"
    $H step 8 0.0333333
    print -r -- "{\"mirrored\":$mirrored,\"sample\":$($H lua 'return S2A2.read()')}" >> $out
  done
done
