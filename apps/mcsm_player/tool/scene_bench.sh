#!/bin/zsh
# scene_bench.sh [scene_bench args…]: the per-scene frame-time bench
# (tools/profiler/bin/scene_bench.dart): builds the release player (the
# patched engine when there is one) from the working tree in a mirror, then
# plays every Ep101 and Ep102 debug-menu scene and the manifest's run
# stretches unattended and silent at the user's window size, and prints
# p50/p95/p99/max frame gaps and the frames over 16.7 ms per scene. E.g.
#   scene_bench.sh                         every entry
#   scene_bench.sh --only='ep102/'         a subset (a regexp on the names)
#   scene_bench.sh --compare=<earlier out> before → after in the table
# MCSM_SYNC_SRC / MCSM_SYNC_WORK pick the source and mirror (sync.sh);
# SCENE_BENCH_PLAYER=<binary> skips the build. Results land in
# $MCSM_DATA/bench/scenes-<stamp>/ (results.json, table.md, per-entry
# profiles). Run it on a quiet machine: the load average is in the table.
set -e
source ${0:A:h:h:h:h}/tools/toolchain/env.sh
repo=${0:A:h:h:h:h}
bin=$SCENE_BENCH_PLAYER
if [[ -z $bin ]]; then
  app=$(${0:A:h}/sync.sh)
  echo "scene_bench: building on the $mcsm_engine_desc"
  (cd $app && flutter build macos --release $mcsm_engine_args > /dev/null)
  bin=$app/build/macos/Build/Products/Release/mcsm_player.app/Contents/MacOS/mcsm_player
fi
# The bench in its own process group, killed whole on exit, INT or TERM (it
# kills its players' groups itself; this covers a bench killed hard).
cd $repo
perl -e 'setpgrp(0, 0); exec @ARGV' -- dart run tools/profiler/bin/scene_bench.dart \
  --player=$bin "$@" & pg=$!
trap 'kill -TERM -- -$pg 2>/dev/null; true' EXIT
trap 'exit 130' INT TERM
wait $pg
