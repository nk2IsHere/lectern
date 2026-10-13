#!/bin/zsh
# play.sh [mcsm_player args…]: mirrors the repo to the APFS toolchain image
# (attaching it if needed), builds the release player there and plays the
# treehouse slice in real time on S1's own Lua (mouse and keyboard). Extra args pass through, e.g.
#   --input=<script.json>     scripted clicks and keys (mcsm_game InputScript)
#   --look=pbr                flutter_scene's default materials
#   --audio=off               silent
#   --capture=<dir> --at=5,12 write frames + events.jsonl (+ audio.wav) instead
#   --glow=off                without S1's glow pass
#   --camera=<ex,ey,ez>:<tx,ty,tz>:<fovY°>  a debug view (Telltale frame)
#   --start-at=chore:<name>|line:<text>|t:<s>  fast-forward there first
#   --route=<file>            the input that gets there: a run's route.jsonl
#                             (runs/<stamp>/route.jsonl, or a dump's) or an
#                             input script; without one, --start-at uses the
#                             slice's golden route (tool/routes/<scene>.json)
#   --profile=<dir>           per-frame phase timings + summary.txt (perf spec R2)
# Keys: F1 the debug panel (pause/step/speed, dump, skip forward, restart at,
# frame graph, tracer), F12 dump (state.json + screenshot + route under
# runs/<stamp>/dumps/<n>/), F3 the event strip. Every run records its input
# to runs/<stamp>/route.jsonl; replaying it reproduces the run exactly.
set -e
export PATH=/Volumes/mcsm-toolchain/flutter/bin:$PATH PUB_CACHE=/Volumes/mcsm-toolchain/pub-cache
app=$(${0:A:h}/sync.sh)
(cd $app && flutter build macos --release > /dev/null)
exec $app/build/macos/Build/Products/Release/mcsm_player.app/Contents/MacOS/mcsm_player \
  --slice=/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse \
  --routes=${0:A:h}/routes "$@"
