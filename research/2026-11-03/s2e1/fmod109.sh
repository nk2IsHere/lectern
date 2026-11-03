#!/bin/zsh
# fmod109.sh <command>: the Mac side of the FMOD 1.09.04 render oracle
# (fmod109-ws.sh on the workstation: scripts in $MCSM_WS_ROOT/agents/<name>/fmod109,
# the harness in C:\mcsm\fmod109 of the S2 oracle's prefix). Run every command
# inside the coordinator's Wine lock (an S1 instance or the S2 slot):
#   data/work/coordinator/winelock.sh [--s2] <name> research/2026-11-03/s2e1/fmod109.sh <command>
#
#   deploy                 copy the scripts up and set the prefix up
#   bank <name>…           extract S2 banks (mcsm cat) and copy them up
#   unbank <name>…         delete banks from the workstation (its disk is small)
#   in <file>…             copy input WAVs up (C:\mcsm\fmod109\in\<base name>)
#   run <py> <args>        run a script there (output paths: C:\mcsm\fmod109\out\…)
#   pull <dir>             move everything in C:\mcsm\fmod109\out into <dir>
#   du
set -e
here=${0:A:h}
repo=${here:h:h:h}
. $repo/tools/toolchain/private_env.sh
mcsm_need MCSM_WS_HOST MCSM_WS_ROOT
name=${MCSM_AGENT:-s2e1}
W=$MCSM_WS_ROOT/agents/$name/fmod109
O=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/fmod109
ws() { ssh -o BatchMode=yes -o LogLevel=ERROR $MCSM_WS_HOST "$@"; }
wo() { ws "MCSM_WINE_INSTANCE=${MCSM_WINE_INSTANCE:-} MCSM_FMOD109_DIR=$W bash $W/bin/fmod109-ws.sh $*"; }

cmd=${1:-help}; shift || true
case $cmd in
deploy)
  ws "mkdir -p $W/bin"
  scp -q $here/fmod109-ws.sh $MCSM_WS_HOST:$W/bin/
  wo setup
  scp -q $here/*.py $MCSM_WS_HOST:$O/
  ;;
push)
  scp -q $here/*.py $MCSM_WS_HOST:$O/
  ;;
bank)
  for b in "$@"; do
    t=$(mktemp -d)
    (cd $repo && dart run tools/mcsm/bin/mcsm.dart cat ${MCSM_S2:-$repo/../../../s2} "$b.bank" > "$t/$b.bank")
    scp -q "$t/$b.bank" "$MCSM_WS_HOST:$O/banks/"
    rm -rf $t
  done
  ;;
unbank)
  for b in "$@"; do ws "rm -f '$O/banks/$b.bank'"; done
  ;;
in)
  for f in "$@"; do scp -q "$f" "$MCSM_WS_HOST:$O/in/"; done
  ;;
run)
  wo run "${(q)@}"
  ;;
pull)
  mkdir -p $1
  ws "cd '$O/out' && ls | grep -q . && tar cf - . && rm -f ./*" | tar xf - -C $1
  ;;
du) wo du ;;
*) sed -n 2,15p $0 ;;
esac
