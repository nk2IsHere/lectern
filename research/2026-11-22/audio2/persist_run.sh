#!/bin/zsh
# persist_run.txt on the S2 oracle the Wine lock gave; its replies go to stdout.
# Under winelock.sh --s2:  persist_run.sh <worktree> <vm dir>
set -u
cd $1
OUT=$2 timeout 1500 dart tools/oracle/harness.dart --season=2 --timeout=1400 run research/2026-11-22/audio2/persist_run.txt
