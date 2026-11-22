#!/bin/zsh
# Plays S2 clips alone on Jesse at the Ep203 Prison Office debug start in Minecraft2.exe and reads his
# bones (research/2026-11-03/s2a2/cspk2_oracle.lua) at the given controller times; one JSON line per
# sample to <out dir>/<clip>.jsonl, which research/2026-11-03/s2a2/cspk2_pose.dart compares with the
# decoder (the clip as its fourth argument). Run from the worktree root inside the S2 Wine lock:
#   winelock.sh --s2 <name> research/2026-11-22/anim3/wrist_clips.sh <out dir> <clip>:<t1>,<t2>… …
set -e
H=(dart tools/oracle/harness.dart)
out=$1; shift; mkdir -p $out
D=research/2026-11-03/s2a2
tools/oracle/wine/season2/start.sh
$H dt 0.0333333
$H debug-start Minecraft203 "Prison Office"
$H waitframes 400 300
$H pause
$H lua "$(cat $D/cspk2_oracle.lua)"
for spec in "$@"; do
  clip=${spec%%:*}; times=(${(s:,:)${spec#*:}})
  for mirrored in false true; do
    $H lua "return S2A2.play('$clip', nil, $mirrored)"
    $H step 1 0.0333333
    for tb in $times; do
      $H lua "return S2A2.set($tb, 0)"
      $H step 8 0.0333333
      print -r -- "{\"mirrored\":$mirrored,\"sample\":$($H lua 'return S2A2.read()')}" >> $out/${clip%.anm}.jsonl
    done
  done
done
