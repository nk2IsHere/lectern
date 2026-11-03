#!/bin/zsh
# Runs a reference script (default treasure-reference.txt) in the S2 oracle
# and fetches its event log directory from the prefix (events.log appends,
# so each run takes a VM directory of its own).
# Under winelock.sh --s2: run_reference.sh <worktree> <out dir> [pick] [script] [vm dir]
set -u
W=$1; OUT=$2; PICK=${3:-1}; SCRIPT=${4:-treasure-reference.txt}; VMD=${5:-s2c2}
cd $W
mkdir -p $OUT
H=(dart tools/oracle/harness.dart --season=2 --timeout=900)
OUT=$OUT PICK=$PICK VMD=$VMD $H run research/2026-11-03/s2c2/$SCRIPT
$H fetch "C:/mcsm/oracle/harness/$VMD" $OUT/vm
