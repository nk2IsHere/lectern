#!/bin/zsh
# Runs newgame-branch.txt in the S2 oracle with the picks P1..P12 (0: let the
# timer run out) and fetches its event log (each run takes a VM directory
# and save slot of its own).
# Under winelock.sh --s2: run_newgame.sh <worktree> <out dir> <name> <stop script> <frames> <P1> [P2 .. P12]
# DRIVE=<drive.json> adds a drive script (drive_lua.py); RAND=1 the Lua
# generator's draws.
set -u
W=$1; OUT=$2; NAME=$3; STOP=$4; FRAMES=$5; shift 5
P=($@ 0 0 0 0 0 0 0 0 0 0 0 0)
cd $W
mkdir -p $OUT
# The harness built from this worktree (the wall-clock delta pinned to the
# fixed dt), swapped in for the run and put back after it.
. tools/toolchain/private_env.sh
G=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/s2
dll=$(tools/oracle/harness/season2/build.sh) || exit 1
ssh -o BatchMode=yes $MCSM_WS_HOST "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
trap "ssh -o BatchMode=yes $MCSM_WS_HOST 'mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
scp -q $dll $MCSM_WS_HOST:$G/d3d11.dll.new && ssh -o BatchMode=yes $MCSM_WS_HOST "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
DRIVE_LUA=$(python3 research/2026-11-04/s2g1/drive_lua.py "${DRIVE:-}")
export DRIVE_LUA
# RAND=1 adds the Lua generator's draws (rand_lua.txt).
RAND_LUA=$([[ -n ${RAND:-} ]] && tr '\n' ' ' < research/2026-11-04/s2g1/rand_lua.txt)
export RAND_LUA
H=(timeout 1800 dart tools/oracle/harness.dart --season=2 --timeout=1700)
OUT=$OUT VMD=$NAME SLOT=$NAME STOP=$STOP FRAMES=$FRAMES P1=$P[1] P2=$P[2] P3=$P[3] P4=$P[4] P5=$P[5] P6=$P[6] P7=$P[7] P8=$P[8] P9=$P[9] P10=$P[10] P11=$P[11] P12=$P[12] $H run research/2026-11-04/s2g1/${SCRIPT:-newgame-branch.txt}
$H fetch "C:/mcsm/oracle/harness/$NAME" $OUT/vm
