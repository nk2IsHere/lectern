#!/bin/zsh
# run.sh <timeoutSeconds> <spike args...>: runs the spike app with a timeout.
app=/Volumes/mcsm-toolchain/research-sp3e2/shadowspike/build/macos/Build/Products/Release/render_proof.app/Contents/MacOS/render_proof
t=$1; shift
$app "$@" & pid=$!
for i in $(seq 1 $t); do kill -0 $pid 2>/dev/null || break; sleep 1; done
if kill -0 $pid 2>/dev/null; then echo "spike: timeout after ${t}s"; kill $pid; sleep 1; kill -9 $pid 2>/dev/null; exit 124; fi
wait $pid
