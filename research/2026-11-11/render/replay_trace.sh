#!/bin/zsh
# replay_trace.sh <player binary> <plan dir> <out dir> (SLICE=<slice> for another slice's shaders): the replay bench on
# a plan (every frame the same passes) with the S2 pass log, and a 3 s Metal
# System Trace of it; gpu-intervals.xml and passes.txt in <out dir>.
B=$1 P=$2 out=$3
rm -rf "${out:?}"; mkdir -p $out
export MCSM_DATA=/Users/nk2/Desktop/mcsm/data MCSM_BACKGROUND=1 MCSM_S2_REPLAY_BENCH=600 MCSM_S2_PASS_LOG=$out/passes.txt
echo "load $(sysctl -n vm.loadavg)" > $out/load.txt
$B --s2-replay=$P --slice=${SLICE:-/Users/nk2/Desktop/mcsm/data/converted/s2/slices/ep201} --background=on --saves=off > $out/stdout.log 2>&1 &
pid=$!
for i in $(seq 1 240); do [[ -s $out/passes.txt ]] && break; kill -0 $pid 2>/dev/null || break; sleep 0.5; done
sleep 4
timeout 60 xcrun xctrace record --template 'Metal System Trace' --attach $pid --time-limit 3s --output $out/x.trace > $out/xctrace.txt 2>&1
cp $out/passes.txt $out/passes-at-trace.txt
wait $pid
echo "exit $? load $(sysctl -n vm.loadavg)" >> $out/load.txt
timeout 300 xcrun xctrace export --input $out/x.trace --xpath '/trace-toc/run[@number="1"]/data/table[@schema="metal-gpu-intervals"]' > $out/gpu-intervals.xml
rm -rf $out/x.trace
