#!/bin/zsh
# research/2026-11-03/s2a2/cspk2_oracle.sh for one Ep203 clip: Jesse at the Prison Office debug start plays
# rec_env_prisonMaze_return_amb_bringItDownJesse_1_polish_Jesse_1.anm alone, and his bones are read at 0.5 and 1.4 s.
# Run from the worktree root inside the S2 Wine lock:
#   winelock.sh --s2 <name> research/2026-11-22/anim2/wrist_oracle.sh <out>
set -e
H=(dart tools/oracle/harness.dart)
out=$1; : > $out
D=research/2026-11-03/s2a2
tools/oracle/wine/season2/start.sh
$H dt 0.0333333
$H debug-start Minecraft203 "Prison Office"
$H waitframes 400 300
$H pause
$H lua "$(cat $D/cspk2_oracle.lua)"
for mirrored in false; do
  $H lua "return S2A2.play('rec_env_prisonMaze_return_amb_bringItDownJesse_1_polish_Jesse_1.anm', nil, $mirrored)"
  $H step 1 0.0333333
  for tb tf in 0.5 0 1.4 0; do
    $H lua "return S2A2.set($tb, $tf)"
    $H step 8 0.0333333
    print -r -- "{\"mirrored\":$mirrored,\"sample\":$($H lua 'return S2A2.read()')}" >> $out
  done
done
