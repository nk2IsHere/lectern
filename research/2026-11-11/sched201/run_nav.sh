#!/bin/zsh
# Runs nav-seed.txt in the S2 oracle with this worktree's harness DLL (put in
# for the run and the kept one restored after, as ../cull201/run_cut.sh does)
# and fetches its events.
# Under winelock.sh --s2: run_nav.sh <worktree> <out dir> <name> <lua seed|off> <drive.json> <P1> [P2 .. P12]
set -u
W=$1; OUT=$2; NAME=$3; LUASEED=$4; DRIVE=$5; shift 5
P=($@ 0 0 0 0 0 0 0 0 0 0 0 0)
cd $W
mkdir -p $OUT
. tools/toolchain/private_env.sh
G=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/s2
dll=$(tools/oracle/harness/season2/build.sh) || exit 1
ssh -o BatchMode=yes $MCSM_WS_HOST "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
trap "ssh -o BatchMode=yes $MCSM_WS_HOST 'mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
scp -q $dll $MCSM_WS_HOST:$G/d3d11.dll.new && ssh -o BatchMode=yes $MCSM_WS_HOST "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
DRIVE_LUA=$(python3 research/2026-11-04/s2g1/drive_lua.py "$DRIVE")
export DRIVE_LUA
T=${TIMEOUT:-3300}
H=(timeout $T dart tools/oracle/harness.dart --season=2 --timeout=$((T - 100)))
OUT=$OUT VMD=$NAME SLOT=$NAME LUASEED=$LUASEED P1=$P[1] P2=$P[2] P3=$P[3] P4=$P[4] P5=$P[5] P6=$P[6] P7=$P[7] P8=$P[8] P9=$P[9] P10=$P[10] P11=$P[11] P12=$P[12] $H run research/2026-11-11/sched201/nav-seed.txt
