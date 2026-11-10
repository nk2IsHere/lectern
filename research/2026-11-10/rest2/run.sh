#!/bin/zsh
# Runs a harness script of this folder in the S2 oracle with this tree's
# harness swapped in for the run, fetches its VM directory, and stops the
# exe. Under winelock.sh --s2:
#   run.sh <worktree> <out dir> <name> <script> [VAR=value …]
# The script's ${VMD} is <name> (a new VM directory), ${OUT} the out dir;
# DRIVE=<drive.json> makes ${DRIVE_LUA} (research/2026-11-04/s2g1/drive_lua.py).
set -u
W=$1; OUT=$2; NAME=$3; SCRIPT=$4; shift 4
cd $W
mkdir -p $OUT
. tools/toolchain/private_env.sh
G=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/s2
dll=$(tools/oracle/harness/season2/build.sh) || exit 1
ssh -o BatchMode=yes $MCSM_WS_HOST "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
trap "tools/oracle/wine/season2/stop.sh >/dev/null 2>&1; ssh -o BatchMode=yes $MCSM_WS_HOST 'mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
scp -q $dll $MCSM_WS_HOST:$G/d3d11.dll.new && ssh -o BatchMode=yes $MCSM_WS_HOST "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
DRIVE_LUA="$(python3 research/2026-11-04/s2g1/drive_lua.py "${DRIVE:-}") ${EXTRA_EVERY:-}"
export DRIVE_LUA OUT VMD=$NAME
for kv in "$@"; do export "$kv"; done
T=${TIMEOUT:-1800}
H=(timeout $T dart tools/oracle/harness.dart --season=2 --timeout=$((T - 100)))
$H run research/2026-11-10/rest2/$SCRIPT
$H fetch "C:/mcsm/oracle/harness/$NAME" $OUT/vm
