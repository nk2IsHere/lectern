#!/bin/zsh
# The four new-game branch references (answer 1, 2 or 3 at every treasure
# room choice, or every timer left to run out), each in its own hold of
# the S2 oracle: run_all_newgame.sh <worktree> <out root> <tag>
set -u
W=$1; ROOT=$2; TAG=$3
for b in 1 2 3 0; do
  name=s2g1${TAG}b$b
  timeout 1700 $W/../coordinator/winelock.sh --s2 s2g1 $W/research/2026-11-04/s2g1/run_newgame.sh $W $ROOT/branch-$b $name BeaconTown.lua 60 $b $b $b $b > $ROOT/branch-$b.log 2>&1
  echo "branch $b exit $?"
done
