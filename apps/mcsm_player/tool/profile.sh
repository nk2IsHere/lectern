#!/bin/zsh
# profile.sh <outDir> <mcsm_player args…>: builds the profile app, runs it
# unattended (--background=on) with --profile=<outDir>, and attaches the
# VM-service profiler (tools/profiler) for each window in PROFILE_WINDOWS
# ("name:t0:t1 …", game seconds): CPU samples, GC pauses and allocation by
# class land in <outDir>/<name>.json (perf plan C1). Extra VM flags for the
# run: MCSM_DART_FLAGS (passed as the engine's dart-flags switch; release and
# profile builds reject most; a self-built mcsm6 profile engine, which this
# builds on when there is one, also takes --no-inline-alloc and --profile_vm:
# prismarine's third_party/flutter_engine/README.md). PROFILE_MODE=debug builds JIT instead, where
# PROFILE_TRACE (class names) works with MCSM_DART_FLAGS=--no-inline-alloc:
# per-allocation call sites (timings are then not representative).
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
(cd $repo/tools/profiler && PROFILE_TRACE="$PROFILE_TRACE" dart run bin/profile.dart $ws $out/frames.jsonl $out ${=PROFILE_WINDOWS}) || true
grep -E 'gaps|^tick.total' $out/summary.txt 2>/dev/null | head -4 || true
