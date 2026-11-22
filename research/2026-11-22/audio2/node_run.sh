#!/bin/zsh
# node_run.txt on the S2 oracle the Wine lock gave, its events fetched into OUT.
# Under winelock.sh --s2:  [FIRST=<project>] node_run.sh <worktree> <out dir> <vm dir> <set> <button> <node> <frames> [pre Lua]
set -u
W=$1; OUT=$2; VMD=$3
cd $W
mkdir -p $OUT
H=(timeout 1500 dart tools/oracle/harness.dart --season=2 --timeout=1400)
OUT=$VMD FIRST=${FIRST:-$4} SET=$4 BUTTON=$5 NODE=$6 FRAMES=$7 PRE=${8:-} $H run research/2026-11-22/audio2/node_run.txt
$H fetch "C:/mcsm/oracle/harness/$VMD" $OUT
