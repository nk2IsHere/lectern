#!/bin/bash
# look2.sh : S2d's second oracle session, at the treasure-room view s2a3 compared against
# (cs_Enter_1 = 3.533 s). Run from the repo root on the Mac:
#   data/work/coordinator/winelock.sh --s2 s2d1 research/2026-11-03/s2d1/oracle/look2.sh [phase…]
# Phases (default: all):
#   start    the game with RenderDoc's layer and DXVK's descriptor heap and descriptor buffers off
#            (DXVK_CONFIG), which the RTX's replay of DXVK 3.1.1 captures loses the device on
#   frames   debug start, Ellie's banner hidden, seek cs_Enter_1 to 3.5 s, one 1/30 s step, the frame
#            captured, the render prefs and the scene's EnvLights dumped, a RenderDoc capture of the
#            held frame, then the same frame with every EnvLight's intensity at 0 (dt 0) and restored
#   replay   rdc_frame.py over the capture on the RTX: every pass's colour targets
#   fetch    frames, prefs, lights and pass images to data/evidence/s2d1/oracle2; stop the game
set -uo pipefail
cd "$(dirname "$0")/../../../.."
R=$(pwd)
DATA=${MCSM_MAIN_DATA:-$(cd "$R/../.." && pwd)}
export PATH=$DATA/flutter/bin:$PATH PUB_CACHE=$DATA/pub-cache
. tools/oracle/wine/season2/_s2.sh
H=(dart tools/oracle/harness.dart)
S=research/2026-11-03/s2d1/oracle
WSA=$MCSM_WS_ROOT/agents/s2d1
WC=$MCSM_WS_ROOT/agents/winecle
OUT=$DATA/evidence/s2d1/oracle2
CW='C:\mcsm\oracle\harness\s2d1b'
DT=0.0333333
SCENE=adv_orderHallTreasureRoom201.scene
phases=("$@")
[[ ${#phases[@]} -eq 0 ]] && phases=(start frames replay fetch)
mkdir -p "$OUT"

rdc() {
  local before; before=$(ws "ls $WSA/rdc2 2>/dev/null | wc -l")
  ws "python3 -I $WC/bin/xkey.py F12 :90"
  for _ in $(seq 1 60); do
    sleep 2
    [[ $(ws "ls $WSA/rdc2 2>/dev/null | wc -l") -gt $before ]] && { sleep 8; ws "ls -l $WSA/rdc2"; return 0; }
  done
  echo "rdc: no capture after 120 s" >&2
  return 1
}

for ph in "${phases[@]}"; do
  case $ph in
  start)
    ws "mkdir -p $WSA/rdc2 && $WO stop > /dev/null; \
      DXVK_CONFIG='dxvk.enableDescriptorHeap = False; dxvk.enableDescriptorBuffer = False' \
      VK_ADD_IMPLICIT_LAYER_PATH=$WC/renderdoc-layer ENABLE_VULKAN_RENDERDOC_CAPTURE=1 \
      RENDERDOC_CAPFILE=$WSA/rdc2/Minecraft2 $WO start" || exit 1
    ;;
  frames)
    "${H[@]}" dt $DT
    "${H[@]}" every 'code=if AgentExists("obj_bannersEllie201") and not AgentIsHidden("obj_bannersEllie201") then AgentHide("obj_bannersEllie201", true) AgentSetWorldPos("obj_bannersEllie201", Vector(0, -1000, 0)) end'
    "${H[@]}" debug-start Minecraft201 "Treasure Room Intro" || exit 1
    "${H[@]}" wait "(H.controller_time('Lukas', 'cs_Enter_1') or 0) > 0" 120 || exit 1
    "${H[@]}" pause
    "${H[@]}" lua "$(cat research/2026-11-02/s2h1/oracle/s2h.lua)"
    "${H[@]}" lua "$(cat $S/look2.lua)"
    "${H[@]}" lua 'return L2.prefs()' > "$OUT/prefs.json"
    "${H[@]}" lua "return L2.envLights('$SCENE')" > "$OUT/envlights.json"
    "${H[@]}" seek "H.controller_time('Lukas', 'cs_Enter_1')" 3.5 $DT
    sleep 4
    "${H[@]}" capture "$CW\\view" 1 - "return H.controller_time('Lukas', 'cs_Enter_1')"
    "${H[@]}" step 1 $DT
    "${H[@]}" capture-stop
    "${H[@]}" capture-flush
    sleep 2
    rdc
    "${H[@]}" lua "return L2.scaleEnv('$SCENE', 0)"
    "${H[@]}" capture "$CW\\noenv" 1 - "return H.controller_time('Lukas', 'cs_Enter_1')"
    "${H[@]}" step 1 0
    "${H[@]}" capture-stop
    "${H[@]}" capture-flush
    "${H[@]}" lua 'return L2.restoreEnv()'
    "${H[@]}" capture "$CW\\restored" 1 - "return H.controller_time('Lukas', 'cs_Enter_1')"
    "${H[@]}" step 1 0
    "${H[@]}" capture-stop
    "${H[@]}" capture-flush
    ;;
  replay)
    scp -q $S/rdc_frame.py "$WH:$WSA/"
    ws "cd $WSA && f=\$(ls -t rdc2/*.rdc | head -1) && rm -rf p2 && mkdir -p p2 && HOME=$WSA/home DISPLAY=:90 \
      RDC_IN=\$f RDC_OUT=p2 timeout 2400 $WC/renderdoc/renderdoc_1.46/bin/qrenderdoc --python $WSA/rdc_frame.py \
      > p2/qrd.log 2>&1; cat p2/log.txt; ls p2 | wc -l; du -sh p2"
    ;;
  fetch)
    "${H[@]}" fetch "$CW" "$OUT"
    mkdir -p "$OUT/passes"
    scp -q -r "$WH:$WSA/p2/." "$OUT/passes/" || true
    ws "$WO stop"
    ;;
  esac
done
