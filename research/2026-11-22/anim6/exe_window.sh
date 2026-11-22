#!/bin/zsh
# exe_window.sh <out dir> <debug button> <start> <frames> <capture every> <joint every> <agents and joints, Lua>:
# a Minecraft204 debug start (EP=205: Minecraft205's, research/2026-11-21/ep205b/run_exe.sh) (KEYS added to the button's command, Ep202's drive or DRIVE) that logs the named joints'
# world places and the agents' controllers (research/2026-11-22/anim5/joints_every.lua) every <joint every> frames and
# captures the back buffer every <capture every> frames, both from frame <start> for <frames> frames
# (window_run.txt); run from the worktree root inside winelock.sh --s2 <name>.
OUT=$1; BUTTON=$2; START0=$3; FR=$4; CAP=$5; JE=$6
LUA="JW_F0 = $START0 JW_F1 = $((START0 + FR)) JW_EVERY = $JE JW_AG = $7 $(grep -v '^ *--' research/2026-11-22/anim5/joints_every.lua | tr '\n' ' ')"
EXTRA_EVERY=$LUA START=$START0 COUNT=$((FR / CAP + 1)) TIMEOUT=$(((START0 + FR) / 6 + 900)) \
  SCRIPT=../../2026-11-22/anim6/window_run.txt DRIVE=${DRIVE:-$MCSM_DATA/evidence/ep202x/drive/ep202.json} \
  EP=Minecraft${EP:-204} research/2026-11-21/$([[ ${EP:-204} == 205 ]] && echo ep205b || echo ep204)/run_exe.sh $PWD $OUT anim6_$(basename $OUT) "$BUTTON" $FR $CAP
