#!/bin/zsh
# Lists each Season 2 episode project's debug-menu buttons (the debug starts
# the sweep can open), from the Mac under the coordinator's
# winelock.sh --s2 <name> <this script> <out file>.
D=${0:A:h}
REPO=${D:h:h:h}
cd $REPO
source tools/toolchain/env.sh >/dev/null 2>&1
H=(dart tools/oracle/harness.dart)
tools/oracle/wine/season2/start.sh || exit 1
for p in Minecraft201 Minecraft202 Minecraft203 Minecraft204 Minecraft205; do
  echo "== $p"
  $H --timeout=120 debug-start $p 1 >/dev/null 2>&1
  $H debug-buttons
done > $1
tools/oracle/wine/season2/stop.sh
