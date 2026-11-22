#!/bin/zsh
# exe_ctl.sh <out dir> <debug button> <frames> <from> <to> <every> <agents, Lua list>: a Minecraft204 debug start
# (research/2026-11-21/ep204/run_exe.sh, Ep202's drive) logging the agents' controllers every <every> frames from
# <from> to <to> (ctl_every.lua; a SCRIPT such as ../../2026-11-22/anim4/walk_run.txt may set them later).
OUT=$1; BUTTON=$2; FR=$3
LUA="CTL_F0 = CTL_F0 or $4 CTL_F1 = CTL_F1 or $5 CTL_EVERY = $6 CTL_AG = $7 $(grep -v '^ *--' research/2026-11-22/anim4/ctl_every.lua | tr '\n' ' ')"
EXTRA_EVERY=$LUA TIMEOUT=$((FR / 8 + 900)) DRIVE=${DRIVE:-$MCSM_DATA/evidence/ep202x/drive/ep202.json} \
  research/2026-11-21/ep204/run_exe.sh $PWD $OUT anim4_$(basename $OUT) "$BUTTON" $FR 100000
