#!/bin/bash
# frame.sh : one treasure-room frame of the S2 oracle written out draw by draw (rdc_state.py), the
# reference the port's S2 frame is checked against pass by pass. Run from the repo root on the Mac:
#   data/work/coordinator/winelock.sh --s2 s2r research/2026-11-03/s2r/oracle/frame.sh capture stop
#   research/2026-11-03/s2r/oracle/frame.sh xvfb state fetch xvfb-stop clean   (outside the lock)
# capture: the game with RenderDoc's layer and DXVK's descriptor heap and buffers off (so the
# capture replays), the debug start FRAME_START (default "Treasure Room Intro") with Ellie's banner
# hidden, FRAME_AGENT's (default Lukas) FRAME_CHORE (default cs_Enter_1) sought to FRAME_T (default 3.5 s), FRAME_STEPS more 1/30 s steps if set (past the chore's end),
# FRAME_LUA run if set, one 1/30 s step captured by the harness and by RenderDoc (F12);
# FRAME_PRE_LUA runs before the debug start and FRAME_POST_LUA after the capture, its answer in
# <out>/post_lua.json (e.g. a print hook installed before the start and read after). state: rdc_state.py over the capture on our own Xvfb. fetch: the results
# to data/evidence/s2r/oracle/<FRAME_TAG, default a2>.
# FRAME_DRIVE=<drive.json> drives the start (research/2026-11-04/s2g1/drive_lua.py, after each frame,
# every idle at 0 at speed 1) to the chore, waiting up to FRAME_WAIT s (default 300); FRAME_WSA names
# the workstation directory (default agents/s2r).
set -uo pipefail
cd "$(dirname "$0")/../../../.."
R=$(pwd)
DATA=${MCSM_MAIN_DATA:-$(cd "$R/../.." && pwd)}
export PATH=$DATA/flutter/bin:$PATH PUB_CACHE=$DATA/pub-cache
. tools/oracle/wine/season2/_s2.sh
H=(dart tools/oracle/harness.dart)
S=research/2026-11-03/s2r/oracle
WSA=$MCSM_WS_ROOT/agents/${FRAME_WSA:-s2r}
WC=$MCSM_WS_ROOT/agents/winecle
TAG=${FRAME_TAG:-a2}
OUT=$DATA/evidence/s2r/oracle/$TAG
CW="C:\\mcsm\\oracle\\harness\\s2r_$TAG"
DT=0.0333333
DISP=${FRAME_DISPLAY:-:96}
mkdir -p "$OUT"
while [[ $# -gt 0 ]]; do
ph=$1; shift
case $ph in
capture)
  ws "rm -rf $WSA/rdc; mkdir -p $WSA/rdc && [ -d $WSA/home ] || cp -r $MCSM_WS_ROOT/agents/s2d1/home $WSA/home; $WO stop > /dev/null; \
    DXVK_CONFIG='dxvk.enableDescriptorHeap = False; dxvk.enableDescriptorBuffer = False' \
    VK_ADD_IMPLICIT_LAYER_PATH=$WC/renderdoc-layer ENABLE_VULKAN_RENDERDOC_CAPTURE=1 \
    RENDERDOC_CAPFILE=$WSA/rdc/Minecraft2 $WO start" || exit 1
  "${H[@]}" dt $DT
  EVERY='if AgentExists("obj_bannersEllie201") and not AgentIsHidden("obj_bannersEllie201") then AgentHide("obj_bannersEllie201", true) AgentSetWorldPos("obj_bannersEllie201", Vector(0, -1000, 0)) end'
  if [[ -n ${FRAME_DRIVE:-} ]]; then
    "${H[@]}" lua 'H.keep("drive step", 0) PropertySet("module_walk_animator.prop", "Idle Force Start", 0) return true'
    EVERY="$EVERY if not rawget(_G, \"S2R_FI\") then S2R_FI = true PropertySet(\"module_walk_animator.prop\", \"Idle Force Start\", 0) end $(python3 research/2026-11-04/s2g1/drive_lua.py "$FRAME_DRIVE")"
  fi
  "${H[@]}" every "code=$EVERY"
  [[ -n ${FRAME_PRE_LUA:-} ]] && "${H[@]}" lua "$(cat "$FRAME_PRE_LUA")"
  CT="H.controller_time('${FRAME_AGENT:-Lukas}', '${FRAME_CHORE:-cs_Enter_1}')"
  "${H[@]}" debug-start Minecraft201 "${FRAME_START:-Treasure Room Intro}" || exit 1
  "${H[@]}" wait "($CT or 0) > 0" ${FRAME_WAIT:-300} || exit 1
  "${H[@]}" pause
  "${H[@]}" seek "$CT" ${FRAME_T:-3.5} $DT
  [[ -n ${FRAME_STEPS:-} ]] && "${H[@]}" step "$FRAME_STEPS" $DT
  [[ -n ${FRAME_LUA:-} ]] && "${H[@]}" lua "$(cat "$FRAME_LUA")"
  sleep 4
  "${H[@]}" capture "$CW" 1 - "return $CT"
  "${H[@]}" step 1 $DT
  "${H[@]}" capture-stop
  "${H[@]}" capture-flush
  sleep 2
  ws "python3 -I $WC/bin/xkey.py F12 :90"
  ok=0
  for _ in $(seq 1 60); do
    sleep 2
    n=$(ws "ls $WSA/rdc/*.rdc 2>/dev/null | wc -l")
    [[ $n -gt 0 ]] && { sleep 10; ws "ls -l $WSA/rdc"; ok=1; break; }
  done
  [[ $ok == 1 ]] || { echo "capture: no RenderDoc file after 120 s" >&2; exit 1; }
  "${H[@]}" fetch "$CW" "$OUT/exe"
  [[ -n ${FRAME_POST_LUA:-} ]] && "${H[@]}" lua "$(cat "$FRAME_POST_LUA")" > "$OUT/post_lua.json"
  "${H[@]}" dialog > "$OUT/dialog.json"
  ;;
xvfb)
  ws "cd $WSA && (nohup $WC/tools/xvfb/usr/bin/Xvfb $DISP -screen 0 1280x800x24 -nolisten tcp -noreset > xvfb.log 2>&1 < /dev/null & echo \$! > xvfb.pid); sleep 2; cat xvfb.pid"
  ;;
state)
  scp -q $S/rdc_state.py "$WH:$WSA/"
  ws "cd $WSA && rm -rf st && f=\$(ls -t rdc/*.rdc | head -1) && HOME=$WSA/home DISPLAY=$DISP RDC_IN=\$f RDC_OUT=st RDC_INPUTS=${FRAME_INPUTS:-} RDC_FULL_VB=${FRAME_FULL_VB:-} RDC_FULL_VB_MAX=${FRAME_FULL_VB_MAX:-} \
    timeout 3000 $WC/renderdoc/renderdoc_1.46/bin/qrenderdoc --python $WSA/rdc_state.py > qrd.log 2>&1; tail -2 st/log.txt; du -sh st"
  ;;
fetch)
  rm -rf "$OUT/st" && mkdir -p "$OUT/st"
  ws "cd $WSA && tar cf - st" | tar xf - -C "$OUT"
  ;;
xvfb-stop)
  ws "cd $WSA && [ -f xvfb.pid ] && kill \$(cat xvfb.pid); rm -f xvfb.pid"
  ;;
stop)
  ws "$WO stop"
  ;;
clean)
  ws "rm -rf $WSA/rdc $WSA/st $WSA/qrd.log"
  ;;
*)
  echo "usage: frame.sh [capture] [stop] [xvfb] [state] [fetch] [xvfb-stop] [clean]" >&2
  exit 2
  ;;
esac
done
