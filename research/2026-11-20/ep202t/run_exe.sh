#!/bin/zsh
# rest/run_debug.sh for Ep202: runs this folder's debug_frames.txt (Minecraft202's debug menu, every idle fixed)
# for the run and fetches its frames and events. Under winelock.sh --s2:
#   DRIVE=<drive.json> run_debug.sh <worktree> <out dir> <name> <debug button> <frames> <every>
# SCRIPT names another harness script of this folder; EXTRA_EVERY is more
# `every` code after the drive's (e.g. the idle pins' code, PIN_AT set).
set -u
W=$1; OUT=$2; NAME=$3; BUTTON=$4; FRAMES=$5; EVERY=$6
cd $W
mkdir -p $OUT
. tools/toolchain/private_env.sh
# The Wine lock's instance (1: winecle-s2, n: winecle-s2-<n>), as tools/oracle/wine/season2/_s2.sh has it.
INST=${MCSM_WINE_INSTANCE:-1}
G=$MCSM_WS_ROOT/agents/winecle-s2$([[ $INST == 1 ]] || echo "-$INST")/prefix/drive_c/mcsm/s2
dll=$(tools/oracle/harness/season2/build.sh) || exit 1
ssh -o BatchMode=yes $MCSM_WS_HOST "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
trap "tools/oracle/wine/season2/stop.sh >/dev/null 2>&1; ssh -o BatchMode=yes $MCSM_WS_HOST 'mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
scp -q $dll $MCSM_WS_HOST:$G/d3d11.dll.new && ssh -o BatchMode=yes $MCSM_WS_HOST "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
DRIVE_LUA="$(python3 research/2026-11-04/s2g1/drive_lua.py "${DRIVE:-}") ${EXTRA_EVERY:-}"
export DRIVE_LUA
T=${TIMEOUT:-3600}
H=(timeout $T dart tools/oracle/harness.dart --season=2 --timeout=$((T - 100)))
START=${START:-0} OUT=$OUT VMD=$NAME BUTTON=$BUTTON FRAMES=$FRAMES EVERY=$EVERY COUNT=${COUNT:-1000} $H run research/2026-11-20/ep202t/${SCRIPT:-ridec_lukas.txt}
$H fetch "C:/mcsm/oracle/harness/$NAME" $OUT/vm
