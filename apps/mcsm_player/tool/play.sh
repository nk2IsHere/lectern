#!/bin/zsh
# play.sh [mcsm_player args…]: builds the release player in data/work and plays
# episode 1 (the ep101 slice, UI from the game's assets) in real time on S1's
# own Lua (mouse and keyboard, or a game controller). With no start chosen it
# opens the launcher: the Input device (Auto, Keyboard & mouse, or one of the
# connected controllers; kept in $MCSM_DATA/launcher.json), a new game,
# Continue and the store's game
# saves, recent debug saves, and the game's own debug menu (Episode_Init's
# buttons). Extra args pass through (a later one wins), e.g.
#   --input-device=auto|kbm|pad[:<name or number>]  the input device: as the
#                             original (any controller or keyboard and mouse,
#                             the last input decides), keyboard and mouse
#                             (controllers ignored), or one controller (by
#                             name or number; any with a bare pad), the game
#                             starting in controller mode (beats the
#                             launcher's saved choice)
#   --pad=off                 never read game controllers
#   --slice=<dir>             another slice (…/slices/adv_forestTreehouse)
#   --start=treehouse         the episode from the treehouse instead of TheEnd
#   --start=continue          the latest checkpoint in the save store, as the
#                             main menu's Continue
#   --saves=<dir>|off         the save store (default $MCSM_DATA/saves/default;
#                             the game's own checkpoints persist there)
#   --load=<runs/…/saves/n>   a debug save (F5): its run replayed to that moment
#   --start-at=scene:<adv_x>  fast-forward to a scene's open along the route
#   --autopilot=on|pad        QTEs and struggles play themselves (pad: on the
#                             controller, with its prompts)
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
#
# It builds the last commit (git HEAD) in its own mirror, data/work/mcsm-head,
# so work in progress in the tree never reaches the game; --tree builds the
# working tree instead (data/work/mcsm, the agents' mirror).
set -e
source ${0:A:h:h:h:h}/tools/toolchain/env.sh
# The user's own window: activates and takes focus (env.sh defaults to
# unattended for every other start).
unset MCSM_BACKGROUND
repo=${0:A:h:h:h:h}
if (( ${argv[(I)--tree]} )); then
  argv=(${argv:#--tree})
  app=$(${0:A:h}/sync.sh)
else
  # A detached worktree of HEAD (gitignored data/work/head-src): checking out
  # the new HEAD there updates and removes files as the commit says.
  src=$repo/data/work/head-src
  [[ -e $src/.git ]] || git -C $repo worktree add -q --detach $src HEAD
  git -C $src checkout -q --detach -f $(git -C $repo rev-parse HEAD)
  app=$(MCSM_SYNC_SRC=$src MCSM_SYNC_WORK=$repo/data/work/mcsm-head ${0:A:h}/sync.sh)
  echo "mcsm: playing $(git -C $repo log -1 --format='%h %s' | cut -c1-72)"
fi
# The patched engine when it's there (fetched or built; MCSM_LOCAL_ENGINE=off
# in .env for the stock one): tools/toolchain/env.sh.
echo "mcsm: building on the $mcsm_engine_desc"
(cd $app && flutter build macos --release $mcsm_engine_args > /dev/null)
# The snapshot shadow beside it (writes runs/<stamp>/snapshots).
export MCSM_SNAPSHOT_SHADOW=$(${0:A:h}/build_shadow.sh ${app:h:h})
exec $app/build/macos/Build/Products/Release/mcsm_player.app/Contents/MacOS/mcsm_player \
  --slice=$MCSM_DATA/converted/s1/slices/ep101 \
  --routes=${0:A:h}/routes "$@"
