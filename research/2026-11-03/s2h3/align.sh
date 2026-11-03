#!/bin/zsh
# Runs align.txt in the S2 Wine oracle and fetches the captures.
# Under winelock.sh --s2: align.sh <worktree> <out dir> [vm dir]
set -u
W=$1; OUT=$2; VMD=${3:-s2h3}
cd $W
mkdir -p $OUT
H=(dart tools/oracle/harness.dart --season=2 --timeout=900)
VMD=$VMD $H run research/2026-11-03/s2h3/align.txt > $OUT/run.log 2>&1
$H fetch "C:/mcsm/oracle/harness/$VMD" $OUT/vm
tools/oracle/wine/season2/stop.sh >> $OUT/run.log 2>&1
