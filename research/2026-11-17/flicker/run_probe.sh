#!/bin/zsh
# Runs SCRIPT (rig_probe.txt by default) in the S2 oracle with this tree's
# harness swapped in for the run. Under winelock.sh --s2:
#   [SCRIPT=<file>] [FETCH=1: fetch its frames] DRIVE=<drive.json> run_probe.sh <worktree> <out dir> <name> <debug button> <start>
set -u
W=$1; OUT=$2; NAME=$3; BUTTON=$4
cd $W
mkdir -p $OUT
. tools/toolchain/private_env.sh
G=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/s2
dll=$(tools/oracle/harness/season2/build.sh) || exit 1
ssh -o BatchMode=yes $MCSM_WS_HOST "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
trap "ssh -o BatchMode=yes $MCSM_WS_HOST 'mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
scp -q $dll $MCSM_WS_HOST:$G/d3d11.dll.new && ssh -o BatchMode=yes $MCSM_WS_HOST "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
DRIVE_LUA="$(python3 research/2026-11-04/s2g1/drive_lua.py "${DRIVE:-}") ${EXTRA_EVERY:-}"
export DRIVE_LUA
T=${TIMEOUT:-3600}
H=(timeout $T dart tools/oracle/harness.dart --season=2 --timeout=$((T - 100)))
START=$5 OUT=$OUT VMD=$NAME BUTTON=$BUTTON $H run research/2026-11-17/flicker/${SCRIPT:-rig_probe.txt}
[[ -n ${FETCH:-} ]] && $H fetch "C:/mcsm/oracle/harness/$NAME" $OUT/vm
