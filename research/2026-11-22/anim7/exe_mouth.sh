#!/bin/zsh
# exe_mouth.sh <out dir> <debug button> <start> <frames> <capture every> <agents and mesh stems, Lua>: a Minecraft205
# debug start (research/2026-11-21/ep205b/run_exe.sh, KEYS added to the button's command, Ep202's drive or DRIVE)
# that logs the agents' mouth shapes, visible mouth meshes and controllers every frame (mouth_every.lua) and
# captures the back buffer every <capture every> frames, both from frame <start> for <frames> frames
# (research/2026-11-22/anim6/window_run.txt); run from the worktree root inside winelock.sh --s2 <name>.
# Example: exe_mouth.sh $MCSM_DATA/evidence/anim7/oracle/m34 "Terminal Control Center - Stage 5" 4150 160 2 '{{"Petra","skM1_petra201"},{"Jesse","skM1_jesse201"}}'
OUT=$1; BUTTON=$2; START0=$3; FR=$4; CAP=$5
LUA="MW_F0 = $START0 MW_F1 = $((START0 + FR)) MW_AG = $6 $(grep -v '^ *--' research/2026-11-22/anim7/mouth_every.lua | tr '\n' ' ')"
EXTRA_EVERY=$LUA START=$START0 COUNT=$((FR / CAP + 1)) TIMEOUT=$(((START0 + FR) / 6 + 900)) \
  SCRIPT=../../2026-11-22/anim6/window_run.txt DRIVE=${DRIVE:-$MCSM_DATA/evidence/ep202x/drive/ep202.json} \
  EP=Minecraft205 research/2026-11-21/ep205b/run_exe.sh $PWD $OUT anim7_$(basename $OUT) "$BUTTON" $FR $CAP
