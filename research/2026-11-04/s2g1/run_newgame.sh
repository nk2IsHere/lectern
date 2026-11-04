#!/bin/zsh
# Runs newgame-branch.txt in the S2 oracle with the picks P1..P8 (0: let the
# timer run out) and fetches its event log (each run takes a VM directory
# and save slot of its own).
# Under winelock.sh --s2: run_newgame.sh <worktree> <out dir> <name> <stop script> <frames> <P1> [P2 .. P8]
set -u
W=$1; OUT=$2; NAME=$3; STOP=$4; FRAMES=$5; shift 5
P=($@ 0 0 0 0 0 0 0 0)
cd $W
mkdir -p $OUT
H=(timeout 1500 dart tools/oracle/harness.dart --season=2 --timeout=1200)
OUT=$OUT VMD=$NAME SLOT=$NAME STOP=$STOP FRAMES=$FRAMES P1=$P[1] P2=$P[2] P3=$P[3] P4=$P[4] P5=$P[5] P6=$P[6] P7=$P[7] P8=$P[8] $H run research/2026-11-04/s2g1/${SCRIPT:-newgame-branch.txt}
$H fetch "C:/mcsm/oracle/harness/$NAME" $OUT/vm
