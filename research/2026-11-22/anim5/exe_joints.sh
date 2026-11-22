#!/bin/zsh
# exe_joints.sh <out dir> <debug button> <frames> <from> <to> <every> <agents and joints, Lua> [<capture every>]:
# a Minecraft204 debug start (research/2026-11-21/ep204/run_exe.sh, Ep202's drive) logging named joints' world
# places and the agents' controllers every few frames (joints_every.lua); run from the worktree root inside
# winelock.sh --s2 <name>.
OUT=$1; BUTTON=$2; FR=$3
LUA="JW_F0 = $4 JW_F1 = $5 JW_EVERY = $6 JW_AG = $7 $(grep -v '^ *--' research/2026-11-22/anim5/joints_every.lua | tr '\n' ' ')"
EXTRA_EVERY=$LUA TIMEOUT=$((FR / 8 + 900)) DRIVE=${DRIVE:-$MCSM_DATA/evidence/ep202x/drive/ep202.json} \
  research/2026-11-21/ep204/run_exe.sh $PWD $OUT anim5_$(basename $OUT) "$BUTTON" $FR ${8:-100000}
