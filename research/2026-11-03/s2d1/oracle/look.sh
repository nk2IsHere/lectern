#!/bin/bash
# look.sh : S2d's oracle session in the treasure room. Run from the repo root on the Mac:
#   data/work/coordinator/winelock.sh --s2 s2d1 research/2026-11-03/s2d1/oracle/look.sh [phase…]
# Phases (default: all, in order):
#   start    start Minecraft2.exe with DXVK dumping every shader it compiles (DXBC and its SPIR-V)
#            and app debug markers on, and RenderDoc 1.46's Vulkan layer loaded (S2 is x64, so the
#            WoW64 mapping problem that stops RenderDoc on S1 does not apply)
#   frames   debug start, hide Ellie's banner (as treasure-frames.txt), align on cs_Enter_1 = 1 s,
#            a RenderDoc capture of that held frame, then 2,700 frames at 1/30 s saving every 30th
#            and a second RenderDoc capture at the end
#   tables   gdb dumps of the effect, feature and parameter tables the exe builds at start, added
#            to data/evidence/s2d1/oracle/tables.zip (Python 3.14)
#   fetch    copy the frames, prefs and shader dumps to data/evidence/s2d1/oracle, the captures to
#            data/evidence/s2d1/raw (delete after reading), then stop the game so the next session
#            starts it plain
# The workstation work dir is $MCSM_WS_ROOT/agents/s2d1.
set -uo pipefail
cd "$(dirname "$0")/../../../.."
R=$(pwd)
# env.sh is zsh; this script is bash for _s2.sh. The data dir is the main checkout's (a worktree has
# none): $MCSM_MAIN_DATA, else ../.. of the worktree (data/work/src-<name>).
DATA=${MCSM_MAIN_DATA:-$(cd "$R/../.." && pwd)}
export PATH=$DATA/flutter/bin:$PATH PUB_CACHE=$DATA/pub-cache
. ${MCSM_PRIVATE:-private}/oracle/wine/season2/_s2.sh
H=(dart ${MCSM_PRIVATE:-private}/oracle/harness.dart)
S=research/2026-11-03/s2d1/oracle
WSA=$MCSM_WS_ROOT/agents/s2d1
WC=$MCSM_WS_ROOT/agents/winecle
EV=$DATA/evidence/s2d1
OUT=$EV/oracle
CW='C:\mcsm\oracle\harness\s2d1'
DT=0.0333333
phases=("$@")
[[ ${#phases[@]} -eq 0 ]] && phases=(start frames tables fetch)
mkdir -p "$OUT"

rdc() {  # one RenderDoc capture (F12 on the oracle's display); waits for the file
  local before; before=$(ws "ls $WSA/rdc 2>/dev/null | wc -l")
  ws "python3 -I $WC/bin/xkey.py F12 :90"
  for _ in $(seq 1 60); do
    sleep 2
    [[ $(ws "ls $WSA/rdc 2>/dev/null | wc -l") -gt $before ]] && { sleep 5; ws "ls -l $WSA/rdc"; return 0; }
  done
  echo "rdc: no capture after 120 s" >&2
  return 1
}

for ph in "${phases[@]}"; do
  case $ph in
  start)
    ws "mkdir -p $WSA/rdc $WD/prefix/drive_c/mcsm/oracle/harness/s2d1/dxvk && $WO stop > /dev/null; \
      DXVK_DEBUG=markers DXVK_SHADER_CACHE=0 DXVK_SHADER_DUMP_PATH='C:\\mcsm\\oracle\\harness\\s2d1\\dxvk' \
      VK_ADD_IMPLICIT_LAYER_PATH=$WC/renderdoc-layer ENABLE_VULKAN_RENDERDOC_CAPTURE=1 \
      RENDERDOC_CAPFILE=$WSA/rdc/Minecraft2 $WO start" || exit 1
    ;;
  frames)
    "${H[@]}" dt $DT
    "${H[@]}" every 'code=if AgentExists("obj_bannersEllie201") and not AgentIsHidden("obj_bannersEllie201") then AgentHide("obj_bannersEllie201", true) AgentSetWorldPos("obj_bannersEllie201", Vector(0, -1000, 0)) end'
    "${H[@]}" debug-start Minecraft201 "Treasure Room Intro" || exit 1
    "${H[@]}" wait "(H.controller_time('Lukas', 'cs_Enter_1') or 0) > 0" 120 || exit 1
    "${H[@]}" pause
    "${H[@]}" lua "$(cat $S/prefs.lua)" > "$OUT/prefs.json"
    "${H[@]}" seek "H.controller_time('Lukas', 'cs_Enter_1')" 1.0 $DT
    "${H[@]}" lua 'return GetFrameNumber(), GetTotalTime(), H.controller_time("Lukas", "cs_Enter_1")'
    sleep 4
    rdc
    "${H[@]}" capture "$CW\\acc" 30 - "return H.controller_time('Lukas', 'env_orderHallTreasureRoom_intro_cs_Enter_1.chore')"
    "${H[@]}" step 2700 $DT
    "${H[@]}" capture-stop
    "${H[@]}" capture-flush
    "${H[@]}" lua 'return GetFrameNumber(), GetTotalTime(), H.controller_time("Lukas", "cs_Enter_1")'
    "${H[@]}" dialog > "$OUT/dialog_end.json"
    sleep 2
    rdc
    ;;
  tables)
    scp -q research/2026-11-02/s2h1/oracle/s2gdb.sh $S/tables.gdb "$WH:$WSA/"
    ws "cd $WSA && MCSM_WS_ROOT=$MCSM_WS_ROOT ./s2gdb.sh tables.gdb 60 $WSA/out"
    mkdir -p "$OUT/tables"
    scp -q "$WH:$WSA/out/*.bin" "$OUT/tables/"
    python3.14 -I research/2026-12-02/evidence/evidence_zip.py pack "$OUT/tables" "$OUT/tables.zip"
    ;;
  fetch)
    "${H[@]}" fetch "$CW" "$OUT"
    mkdir -p "$EV/raw"
    scp -q "$WH:$WSA/rdc/*.rdc" "$EV/raw/"
    ws "$WO stop"
    ;;
  esac
done
