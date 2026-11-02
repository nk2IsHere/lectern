#!/bin/zsh
# Holds the S2 oracle for an interactive session: starts the game, then waits
# until the file $1 exists (or 90 min), then stops the game.
# Run: data/work/coordinator/winelock.sh --s2 s2h1 hold.sh <done-file>
cd /Users/nk2/Desktop/mcsm
rm -f $1
tools/oracle/wine/season2/start.sh || exit 1
for i in {1..1080}; do [[ -e $1 ]] && break; sleep 5; done
tools/oracle/wine/season2/stop.sh
rm -f $1
