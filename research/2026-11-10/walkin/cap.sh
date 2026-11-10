#!/bin/zsh
# cap.sh <drive.json> <out dir> <name> <frames>: drive.sh's run with the exe's
# own frames captured from the recording's first frame (WI_F0) for <frames>
# frames (f<frame>.png with frames.jsonl). Under winelock.sh --s2 through
# rest2/with_harness.sh, from the repo root.
set -u
DRIVE=$1; OUT=$2; NAME=$3; N=$4
mkdir -p $OUT
H=(timeout 1500 dart tools/oracle/harness.dart --season=2 --timeout=1400)
CW="C:\\mcsm\\oracle\\harness\\$NAME"
trap 'tools/oracle/wine/season2/stop.sh >/dev/null 2>&1' EXIT INT TERM
tools/oracle/wine/season2/start.sh || exit 1
"${H[@]}" dt 0.033333335
"${H[@]}" lua 'H.keep("drive step", 0) return true'
"${H[@]}" every "code=$(python3 research/2026-11-04/s2g1/drive_lua.py $DRIVE)"
"${H[@]}" debug-start Minecraft201 "${FW_START:-Beacon Town - Freewalk}" || exit 1
"${H[@]}" wait "(H.kept('drive step') or 0) >= 1" 700 || exit 1
"${H[@]}" pause
"${H[@]}" lua 'return WI_F0 - GetFrameNumber()' > $OUT/lead.txt
n=$(tr -dc '0-9-' < $OUT/lead.txt)
[[ $n -gt 1 ]] && "${H[@]}" step $((n - 1)) 0.033333335
sleep 4
"${H[@]}" capture "$CW" 1 - "return GetFrameNumber() - WI_F0"
"${H[@]}" step $N 0.033333335
"${H[@]}" capture-stop
"${H[@]}" capture-flush
sleep 3
"${H[@]}" fetch "$CW" $OUT
