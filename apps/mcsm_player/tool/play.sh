#!/bin/zsh
# play.sh [mcsm_player args…]: builds the release player in data/work and plays
# episode 1 (the ep101 slice, UI from the game's assets) in real time on S1's
# own Lua (mouse and keyboard). With no start chosen it opens the launcher: a
# new game, Continue and the store's game saves, recent debug saves, and the
# game's own debug menu (Episode_Init's buttons). Extra args pass through (a
# later one wins), e.g.
#   --slice=<dir>             another slice (…/slices/adv_forestTreehouse)
#   --start=treehouse         the episode from the treehouse instead of TheEnd
#   --start=continue          the latest checkpoint in the save store, as the
#                             main menu's Continue
#   --saves=<dir>|off         the save store (default $MCSM_DATA/saves/default;
#                             the game's own checkpoints persist there)
#   --load=<runs/…/saves/n>   a debug save (F5): its run replayed to that moment
#   --start-at=scene:<adv_x>  fast-forward to a scene's open along the route
#   --autopilot=on            QTEs and struggles play themselves
#   --ui=overlay              the placeholder overlay instead of the UI assets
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
#   --record-frames=<t>[:<s>] the frame recorder (F6) starts by itself at
#                             runtime t, for s seconds (default 2)
# Keys: F1 the debug panel (pause/step/speed, dump, skip forward, restart at,
# saves, game state, frame graph, tracer), F12 dump (state.json + screenshot +
# route under runs/<stamp>/dumps/<n>/), F5 debug save (runs/<stamp>/saves/<n>/),
# F6 record frames (the next ~2 s: runs/<stamp>/frames/<n>/NNNN.png, half size
# up to 1280 wide, written after the recording, + frames.jsonl: per frame t,
# dt, presented, camera, composer rig, lights, shadow casters and fits, and
# each visible object's look inputs — slots, SH, probe, packed constants,
# solve reused, material mismatches), P pause, [ step, 1–8 speed, F3 the
# event strip. Every run records its input to runs/<stamp>/route.jsonl;
# replaying it reproduces the run exactly.
set -e
source ${0:A:h:h:h:h}/tools/toolchain/env.sh
app=$(${0:A:h}/sync.sh)
(cd $app && flutter build macos --release > /dev/null)
exec $app/build/macos/Build/Products/Release/mcsm_player.app/Contents/MacOS/mcsm_player \
  --slice=$MCSM_DATA/converted/s1/slices/ep101 \
  --routes=${0:A:h}/routes "$@"
