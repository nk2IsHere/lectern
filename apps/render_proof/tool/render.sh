#!/bin/zsh
# render.sh <timeoutSeconds> <render_proof args…>: runs the release app built in the
# work dir and kills it on timeout (exit 124).
app=/Volumes/mcsm-toolchain/work/mcsm/apps/render_proof/build/macos/Build/Products/Release/render_proof.app/Contents/MacOS/render_proof
t=$1; shift
$app "$@" & pid=$!
for i in $(seq 1 $t); do kill -0 $pid 2>/dev/null || break; sleep 1; done
if kill -0 $pid 2>/dev/null; then
  echo "render_proof: error: timeout after ${t}s"; kill $pid; sleep 1; kill -9 $pid 2>/dev/null; exit 124
fi
wait $pid
