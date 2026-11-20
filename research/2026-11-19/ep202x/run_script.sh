#!/bin/zsh
# run_script.sh <worktree> <out dir> <name> <script of this folder>: runs one harness script in the
# S2 oracle with this tree's harness swapped in (DRIVE as run_debug.sh's), fetches its folder and
# stops the game after. Under winelock.sh --s2.
set -u
W=$1; OUT=$2; NAME=$3; SCR=$4
cd $W
mkdir -p $OUT
. tools/toolchain/private_env.sh
G=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/s2
dll=$(tools/oracle/harness/season2/build.sh) || exit 1
ssh -o BatchMode=yes $MCSM_WS_HOST "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
trap "tools/oracle/wine/season2/stop.sh >/dev/null 2>&1; ssh -o BatchMode=yes $MCSM_WS_HOST 'mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
scp -q $dll $MCSM_WS_HOST:$G/d3d11.dll.new && ssh -o BatchMode=yes $MCSM_WS_HOST "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
DRIVE_LUA="$(python3 research/2026-11-04/s2g1/drive_lua.py "${DRIVE:-}")"
export DRIVE_LUA
T=${TIMEOUT:-1800}
H=(timeout $T dart tools/oracle/harness.dart --season=2 --timeout=$((T - 100)))
OUT=$OUT VMD=$NAME $H run research/2026-11-19/ep202x/$SCR
$H fetch "C:/mcsm/oracle/harness/$NAME" $OUT/vm
