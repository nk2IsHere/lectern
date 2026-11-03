#!/bin/zsh
# Runs a harness script (default treasure-probes.txt) in the S2 oracle with a
# harness DLL built from this worktree, swapped in for the run and put back
# after it (the S2 oracle has one instance, held through winelock.sh --s2),
# then fetches the event log directory.
# Under winelock.sh --s2: run_probes.sh <worktree> <out dir> <new vm dir> [pick] [script]
set -u
W=$1; OUT=$2; VMD=$3; PICK=${4:-1}; SCRIPT=${5:-treasure-probes.txt}
cd $W
. tools/toolchain/private_env.sh
G=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/s2
dll=$(tools/oracle/harness/season2/build.sh) || exit 1
ssh -o BatchMode=yes $MCSM_WS_HOST "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
trap "ssh -o BatchMode=yes $MCSM_WS_HOST 'mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
scp -q $dll $MCSM_WS_HOST:$G/d3d11.dll.new && ssh -o BatchMode=yes $MCSM_WS_HOST "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
mkdir -p $OUT
H=(dart tools/oracle/harness.dart --season=2 --timeout=900)
OUT=$OUT PICK=$PICK VMD=$VMD $H run research/2026-11-03/s2c3/$SCRIPT
$H fetch "C:/mcsm/oracle/harness/$VMD" $OUT/vm
