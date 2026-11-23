#!/bin/zsh
# observe.sh <outDir> "<name:t0:t1> …" <dart script> [script args…] runs the
# observe.sh of prismarine's profiler from the pinned checkout with the
# toolchain of this repository. It profiles a headless Dart tool, such as
# packages/mcsm_game/tool/route_bench.dart, over windows of game time. The
# variables are in prismarine's tools/profiler/README.md. The allocation sites
# take the files of mcsm and flutter_scene as own code unless
# PRISMARINE_PROFILE_OURS is set.
set -e
repo=${0:A:h:h:h}
source $repo/tools/toolchain/env.sh
export PRISMARINE_PROFILER_PACKAGES=$repo/.dart_tool/package_config.json
export PRISMARINE_PROFILE_OURS=${PRISMARINE_PROFILE_OURS:-${PROFILE_OURS:-mcsm,flutter_scene}}
exec $($repo/tools/toolchain/prismarine.sh checkout)/tools/profiler/observe.sh "$@"
