#!/bin/zsh
# moment.sh <worktree> <out dir> <name>: moment.txt on the S2 Wine oracle (under winelock.sh --s2) with
# the harness built from the worktree, its frames fetched to <out dir>/vm. The other values come from
# the environment (moment.txt's header).
set -u
W=$1; OUT=$2; NAME=$3
cd $W
mkdir -p $OUT
. tools/toolchain/private_env.sh
INST=${MCSM_WINE_INSTANCE:-1}
G=$MCSM_WS_ROOT/agents/winecle-s2$([[ $INST == 1 ]] || echo "-$INST")/prefix/drive_c/mcsm/s2
dll=$(tools/oracle/harness/season2/build.sh) || exit 1
ssh -o BatchMode=yes $MCSM_WS_HOST "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
trap "tools/oracle/wine/season2/stop.sh >/dev/null 2>&1; ssh -o BatchMode=yes $MCSM_WS_HOST 'mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
scp -q $dll $MCSM_WS_HOST:$G/d3d11.dll.new && ssh -o BatchMode=yes $MCSM_WS_HOST "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
H=(timeout ${TIMEOUT:-1500} dart tools/oracle/harness.dart --season=2 --timeout=$((${TIMEOUT:-1500} - 100)))
OUT=$OUT VMD=$NAME $H run research/2026-11-22/look2/moment.txt
$H fetch "C:/mcsm/oracle/harness/$NAME" $OUT/vm
