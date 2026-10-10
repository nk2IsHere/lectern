#!/bin/zsh
# run.sh <timeoutSeconds> <mcsm_player args…>: runs the release app built in the
# toolchain work dir and kills it on timeout (exit 124).
app=/Volumes/mcsm-toolchain/work/mcsm/apps/mcsm_player/build/macos/Build/Products/Release/mcsm_player.app/Contents/MacOS/mcsm_player
t=$1; shift
$app "$@" & pid=$!
for i in $(seq 1 $t); do kill -0 $pid 2>/dev/null || break; sleep 1; done
if kill -0 $pid 2>/dev/null; then
  echo "mcsm_player: error: timeout after ${t}s"; kill $pid; sleep 1; kill -9 $pid 2>/dev/null; exit 124
fi
wait $pid
