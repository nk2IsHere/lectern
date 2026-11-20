#!/bin/zsh
# run_cb.sh <worktree> <out dir> <id> <script> [every.lua]: one of this folder's harness scripts on Minecraft2.exe,
# with ${EVERY} from the Lua file (default every.lua) and ${PREP} from prep.lua; the oracle's S2 save folder is
# copied first and put back after (then the game restarted once and the folder compared), because these scripts
# write a checkpoint save into the current slot. Run under winelock.sh --s2.
set -u
W=$1; OUT=$2; ID=$3; SCRIPT=$4; R=$W/research/2026-11-20/ep202k
cd $W
mkdir -p $OUT
. tools/toolchain/private_env.sh
export EVERY="$(tr "\n" " " < $R/${5:-every.lua})" PREP="$(tr "\n" " " < $R/prep.lua)" WARN="$(tr "\n" " " < $R/warn.lua)"
SAVES="$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/users/nik/Documents/Telltale Games/s2"
AG=$MCSM_WS_ROOT/agents/ep202k
ssh -o BatchMode=yes $MCSM_WS_HOST "mkdir -p $AG && rm -rf $AG/slot_backup && cp -a '$SAVES' $AG/slot_backup" || exit 1
restore() {
  tools/oracle/wine/season2/stop.sh >/dev/null 2>&1
  ssh -o BatchMode=yes $MCSM_WS_HOST "rsync -a --delete $AG/slot_backup/ '$SAVES/' && echo restored"
  tools/oracle/wine/season2/start.sh >/dev/null 2>&1
  timeout 120 dart tools/oracle/harness.dart --season=2 lua 'return {slot = GetPreferences()["Saved Game Bundle"], latest = tostring(SaveLoad_GetLatestSave())}' 2>&1 | tail -1
  tools/oracle/wine/season2/stop.sh >/dev/null 2>&1
  # A start rotates the folder's session_<n>.estore; anything else differing is reported.
  ssh -o BatchMode=yes $MCSM_WS_HOST "diff -r -q $AG/slot_backup '$SAVES'; rm -rf $AG"
}
trap restore EXIT INT TERM
T=${TIMEOUT:-1500}
H=(timeout $T dart tools/oracle/harness.dart --season=2 --timeout=$((T - 100)))
OUT=$OUT VMD=ep202k_$ID $H run $R/$SCRIPT
$H fetch "C:/mcsm/oracle/harness/ep202k_$ID" $OUT/vm
