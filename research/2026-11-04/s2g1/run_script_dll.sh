#!/bin/zsh
# Runs a harness script with the harness built from this worktree swapped
# in (put back after): run_script_dll.sh <worktree> <script> <out dir>
# Under winelock.sh --s2.
set -u
W=$1; SCRIPT=$2; OUT=$3
cd $W
. tools/toolchain/private_env.sh
G=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/s2
dll=$(tools/oracle/harness/season2/build.sh) || exit 1
ssh -o BatchMode=yes $MCSM_WS_HOST "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
trap "ssh -o BatchMode=yes $MCSM_WS_HOST 'mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
scp -q $dll $MCSM_WS_HOST:$G/d3d11.dll.new && ssh -o BatchMode=yes $MCSM_WS_HOST "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
mkdir -p $OUT
OUT=$OUT timeout 1200 dart tools/oracle/harness.dart --season=2 --timeout=900 run $SCRIPT
