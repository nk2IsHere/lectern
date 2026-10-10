#!/bin/zsh
# run.sh <name> <timeoutSeconds> <args...>: runs the spike app, logs to shots/<name>.log
APP=/Volumes/mcsm-toolchain/spike-2f/spike2f/build/macos/Build/Products/${SPIKE_CONFIG:-Debug}/spike2f.app/Contents/MacOS/spike2f
OUT=/Volumes/mcsm-toolchain/spike-2f/shots
name=$1; shift; t=$1; shift
cd /Volumes/mcsm-toolchain/spike-2f
$APP "$@" > $OUT/$name.log 2>&1 &
PID=$!
for i in $(seq 1 $t); do kill -0 $PID 2>/dev/null || break; sleep 1; done
if kill -0 $PID 2>/dev/null; then echo "TIMEOUT after ${t}s, killing"; kill $PID; sleep 1; kill -9 $PID 2>/dev/null; fi
wait $PID; echo "exit $?"
