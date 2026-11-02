#!/bin/zsh
# play.sh [mcsm_player args…]: builds the release player and plays episode 1
# (the ep101 slice, UI from the game's assets) in real time on S1's own Lua.
# With no start chosen it opens the launcher (input device, new game,
# Continue, game and debug saves, the game's debug menu). Extra args pass
# through (a later one wins); the flags are in lib/src/app/launch/args.dart,
# the debug keys (F1 panel, F12 dump, F5 save, F6 record, F7 review) in
# docs/areas/player.md. Every run records its input to
# runs/<stamp>/route.jsonl, and replaying it reproduces the run exactly.
# It builds the last commit (git HEAD) in its own mirror, data/work/mcsm-head,
# so work in progress never reaches the game; --tree builds the working tree
# instead (data/work/mcsm, the agents' mirror).
set -e
source ${0:A:h:h:h:h}/tools/toolchain/env.sh
# An attended window: activates and takes focus (env.sh defaults to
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
