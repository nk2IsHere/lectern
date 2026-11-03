#!/bin/zsh
# Runs treasure-branch.txt in the S2 oracle with the picks P1..P6 (0: let the
# timer run out) and fetches its event log directory from the prefix (each
# run takes a VM directory and save slot of its own).
# Under winelock.sh --s2: run_branch.sh <worktree> <out dir> <name> <P1> [P2 .. P6]
set -u
W=$1; OUT=$2; NAME=$3; shift 3
P=($@ 0 0 0 0 0 0)
cd $W
mkdir -p $OUT
H=(timeout 1200 dart tools/oracle/harness.dart --season=2 --timeout=950)
OUT=$OUT VMD=$NAME SLOT=$NAME P1=$P[1] P2=$P[2] P3=$P[3] P4=$P[4] P5=$P[5] P6=$P[6] $H run research/2026-11-03/s2c4/${SCRIPT:-treasure-branch.txt}
$H fetch "C:/mcsm/oracle/harness/$NAME" $OUT/vm
