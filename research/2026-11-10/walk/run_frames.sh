#!/bin/zsh
# Runs frames.txt in the S2 oracle (a new game with a drive, frames from
# BeaconTown on) with the picks P1..P12 and fetches its frames and events.
# Under winelock.sh --s2: run_frames.sh <worktree> <out dir> <name> <stop script> <frames> <every> <P1> [P2 .. P12]
# DRIVE=<drive.json> adds a drive script (research/2026-11-04/s2g1/drive_lua.py);
# FROM=<script> starts the frames there (default BeaconTown.lua).
set -u
W=$1; OUT=$2; NAME=$3; STOP=$4; FRAMES=$5; EVERY=$6; shift 6
P=($@ 0 0 0 0 0 0 0 0 0 0 0 0)
cd $W
mkdir -p $OUT
. tools/toolchain/private_env.sh
G=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/s2
dll=$(tools/oracle/harness/season2/build.sh) || exit 1
ssh -o BatchMode=yes $MCSM_WS_HOST "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
trap "ssh -o BatchMode=yes $MCSM_WS_HOST 'mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
scp -q $dll $MCSM_WS_HOST:$G/d3d11.dll.new && ssh -o BatchMode=yes $MCSM_WS_HOST "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
DRIVE_LUA=$(python3 research/2026-11-04/s2g1/drive_lua.py "${DRIVE:-}")
export DRIVE_LUA
T=${TIMEOUT:-4000}
H=(timeout $T dart tools/oracle/harness.dart --season=2 --timeout=$((T - 100)))
OUT=$OUT FROM=${FROM:-BeaconTown.lua} VMD=$NAME SLOT=$NAME STOP=$STOP FRAMES=$FRAMES EVERY=$EVERY COUNT=4000 P1=$P[1] P2=$P[2] P3=$P[3] P4=$P[4] P5=$P[5] P6=$P[6] P7=$P[7] P8=$P[8] P9=$P[9] P10=$P[10] P11=$P[11] P12=$P[12] $H run research/2026-11-10/walk/frames.txt
$H fetch "C:/mcsm/oracle/harness/$NAME" $OUT/vm
