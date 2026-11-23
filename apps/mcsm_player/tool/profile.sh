#!/bin/zsh
# profile.sh <outDir> <mcsm_player args…> builds the profile app and runs it
# unattended with --profile=<outDir>. For each window of PROFILE_WINDOWS, of
# the form "name:t0:t1 …" in game seconds, prismarine's VM-service profiler
# writes the CPU samples, GC pauses and allocation by class into
# <outDir>/<name>.json. MCSM_DART_FLAGS gives Dart flags to the run through
# the dart-flags switch of the engine. Release and profile builds refuse most
# flags. A self-built profile engine, which the build uses when there is one,
# also takes --no-inline-alloc and --profile_vm, as prismarine's
# third_party/flutter_engine/README.md describes. PROFILE_MODE=debug builds a
# JIT app instead. There PROFILE_TRACE with class names and
# MCSM_DART_FLAGS=--no-inline-alloc give the call sites of each allocation,
# with timings that are not representative.
set -e
out=$1; shift
source ${0:A:h:h:h:h}/tools/toolchain/env.sh
app=$(${0:A:h}/sync.sh)
mode=${PROFILE_MODE:-profile}
engine=()
[[ $mode == profile ]] && engine=($mcsm_engine_profile_args)
(cd $app && flutter build macos --$mode $engine > /dev/null)
mkdir -p $out
bin=$app/build/macos/Build/Products/${(C)mode}/mcsm_player.app/Contents/MacOS/mcsm_player
if [[ -n "$MCSM_DART_FLAGS" ]]; then
  export FLUTTER_ENGINE_SWITCHES=1 FLUTTER_ENGINE_SWITCH_1="dart-flags=$MCSM_DART_FLAGS"
fi
# Its own process group (perl's setpgrp; macOS has no setsid), killed
# whole on exit, INT or TERM: nothing outlives the script.
perl -e 'setpgrp(0, 0); exec @ARGV' -- $bin --background=on --profile=$out "$@" \
  > $out/stdout.txt 2>&1 & pid=$!
trap 'kill -TERM -- -$pid 2>/dev/null; sleep 1; kill -KILL -- -$pid 2>/dev/null; true' EXIT
trap 'exit 130' INT TERM
for i in $(seq 1 120); do
  uri=$(grep -m1 -o 'http://127.0.0.1:[0-9]*/[^ ]*/' $out/stdout.txt 2>/dev/null || true)
  [[ -n "$uri" ]] && break
  sleep 1
done
if [[ -z "$uri" ]]; then echo "profile.sh: no VM service URI"; exit 1; fi
ws="ws://${uri#http://}ws"
repo=${0:A:h:h:h:h}
PRISMARINE_PROFILE_OURS=${PRISMARINE_PROFILE_OURS:-mcsm,flutter_scene} \
  dart $repo/tools/profiler/profiler.dart profile $ws $out/frames.jsonl $out ${=PROFILE_WINDOWS} || true
grep -E 'gaps|^tick.total' $out/summary.txt 2>/dev/null | head -4 || true
