#!/bin/zsh
# drive.sh <drive.json> <out dir> <name>: the debug start "Beacon Town -
# Freewalk" (FW_START) in Minecraft2.exe at 1/30 s with a drive script
# (drive.py; its steps run after each frame, as the port's debug_run --drive
# takes them) until its last step, plus 30 frames; the run's events (the
# recorder's `w` lines) are fetched to <out>. Under winelock.sh --s2, from
# the repo root.
set -u
DRIVE=$1; OUT=$2; NAME=$3
mkdir -p $OUT
H=(timeout 900 dart tools/oracle/harness.dart --season=2 --timeout=800)
CW="C:\\mcsm\\oracle\\harness\\$NAME"
N=$(python3 -c "import json,sys; print(len(json.load(open(sys.argv[1]))))" $DRIVE)
trap 'tools/oracle/wine/season2/stop.sh >/dev/null 2>&1' EXIT INT TERM
tools/oracle/wine/season2/start.sh || exit 1
"${H[@]}" dt 0.033333335
"${H[@]}" lua 'H.keep("drive step", 0) return true'
"${H[@]}" events.log "path=$CW\\events.jsonl"
"${H[@]}" every "code=$(python3 research/2026-11-04/s2g1/drive_lua.py $DRIVE)"
"${H[@]}" debug-start Minecraft201 "${FW_START:-Beacon Town - Freewalk}" || exit 1
"${H[@]}" wait "(H.kept('drive step') or 0) >= $N" 700 || exit 1
"${H[@]}" pause
"${H[@]}" step 30 0.033333335
"${H[@]}" every
"${H[@]}" events.log
"${H[@]}" fetch "$CW" $OUT
