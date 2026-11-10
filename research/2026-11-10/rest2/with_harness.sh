#!/bin/zsh
# with_harness.sh <worktree> <cmd…>: runs cmd with that tree's S2 harness DLL
# swapped into the S2 oracle and puts the deployed one back after (the
# deployed DLL can lag the tree's: H.keep, which the drives use). Under
# winelock.sh --s2.
set -u
W=$1; shift
cd $W
. tools/toolchain/private_env.sh
G=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/s2
dll=$(tools/oracle/harness/season2/build.sh) || exit 1
ssh -o BatchMode=yes $MCSM_WS_HOST "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
trap "tools/oracle/wine/season2/stop.sh >/dev/null 2>&1; ssh -o BatchMode=yes $MCSM_WS_HOST 'mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
scp -q $dll $MCSM_WS_HOST:$G/d3d11.dll.new && ssh -o BatchMode=yes $MCSM_WS_HOST "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
"$@"
