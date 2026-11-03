#!/bin/zsh
# gpu_trace.sh <mcsm_player binary> <outDir> <delay s> [player args…]: plays
# unattended and silent at the owner's window with MCSM_GPU_PASS_LOG, records
# a 3 s Metal System Trace after <delay> seconds, exports its GPU intervals
# and prints the GPU time per render pass (gpu_passes.py). E.g. a scene
# bench entry: --slice=… --routes=… --route=<bench out>/<entry>/route.jsonl
# --until=40. The player runs in its own process group, killed on exit.
set -e
bin=${1:?player}; out=${2:?outDir}; delay=${3:?delay}; shift 3
rm -rf $out; mkdir -p $out
uptime > $out/load.txt
MCSM_GPU_PASS_LOG=$out/passes.txt perl -e 'setpgrp(0, 0); exec @ARGV' -- \
  $bin --background=on --saves=off --audio=mute --window=1800x1039 \
  --profile=$out/profile "$@" > $out/stdout.txt 2>&1 &
pg=$!
trap 'kill -TERM -- -$pg 2>/dev/null; true' EXIT
trap 'exit 130' INT TERM
sleep $delay
xcrun xctrace record --template 'Metal System Trace' --attach $pg \
  --time-limit 3s --output $out/x.trace > $out/xctrace.txt 2>&1
wait $pg || true
uptime >> $out/load.txt
xcrun xctrace export --input $out/x.trace --xpath \
  '/trace-toc/run[@number="1"]/data/table[@schema="metal-gpu-intervals"]' \
  > $out/gpu-intervals.xml
python3 ${0:A:h}/gpu_passes.py $out | tee $out/passes-gpu.txt
