#!/bin/bash
# cmp.sh : S2d L1's numeric check of the DXBC translator on the oracle's recorded inputs.
# A RenderDoc capture of the treasure-room view s2a3 compared (cs_Enter_1 at 3.533 s, as s2d1's
# look2.sh), then rdc_cmp.py swaps each pixel shader the frame draws with for our translation and
# compares the targets. Run from the repo root on the Mac:
#   data/work/coordinator/winelock.sh --s2 s2d2 research/2026-11-03/s2d2/oracle/cmp.sh capture replay <glsl dir> stop
#   research/2026-11-03/s2d2/oracle/cmp.sh clean      (deletes the capture)
#   CMP_DISPLAY=:95 cmp.sh xvfb list find <dir> replay <dir> xvfb-stop   (replays outside the lock)
# Phases: capture (start with RenderDoc's layer and DXVK's descriptor heap off, debug start, Ellie's
# banner hidden, seek, one step, F12), replay <glsl dir> (on the oracle's display), stop, clean.
# Other scenes: start, scene <project> <button> <frames> (debug start, run, pause), lua <file>,
# snap (one step and F12), list (the hashes the capture draws with, to $OUT/list.txt), find <dir>
# (`mcsm shaders find` on the Mac into <dir>), then replay <dir>.
# CMP_T sets the cs_Enter_1 time (default 3.5 s); results go to data/evidence/s2d2/cmp[-$RDC_TAG].
# RDC_FILE picks a capture (default the newest in rdc/); RDC_SPV=<variant> replays spv_variants.py's
# SPIR-V instead of compiling the GLSL.
set -uo pipefail
cd "$(dirname "$0")/../../../.."
R=$(pwd)
DATA=${MCSM_MAIN_DATA:-$(cd "$R/../.." && pwd)}
export PATH=$DATA/flutter/bin:$PATH PUB_CACHE=$DATA/pub-cache
. tools/oracle/wine/season2/_s2.sh
H=(dart tools/oracle/harness.dart)
S=research/2026-11-03/s2d2/oracle
WSA=$MCSM_WS_ROOT/agents/s2d2
WC=$MCSM_WS_ROOT/agents/winecle
OUT=$DATA/evidence/s2d2/cmp
DT=0.0333333
mkdir -p "$OUT"
while [[ $# -gt 0 ]]; do
ph=$1; shift
case $ph in
start)
  ws "rm -rf $WSA/rdc; mkdir -p $WSA/rdc && [ -d $WSA/home ] || cp -r $MCSM_WS_ROOT/agents/s2d1/home $WSA/home; $WO stop > /dev/null; \
    DXVK_CONFIG='dxvk.enableDescriptorHeap = False; dxvk.enableDescriptorBuffer = False' \
    VK_ADD_IMPLICIT_LAYER_PATH=$WC/renderdoc-layer ENABLE_VULKAN_RENDERDOC_CAPTURE=1 \
    RENDERDOC_CAPFILE=$WSA/rdc/Minecraft2 $WO start" || exit 1
  "${H[@]}" dt $DT
  ;;
scene)
  P=$1 B=$2 N=$3; shift 3
  "${H[@]}" debug-start "$P" "$B" || exit 1
  "${H[@]}" step "$N" $DT
  "${H[@]}" pause
  ;;
lua)
  "${H[@]}" lua "$(cat "$1")"; shift
  ;;
snap)
  "${H[@]}" step 1 $DT
  sleep 2
  ws "python3 -I $WC/bin/xkey.py F12 :90"
  for _ in $(seq 1 60); do
    sleep 2
    n=$(ws "ls $WSA/rdc/*.rdc 2>/dev/null | wc -l")
    [[ $n -gt 0 ]] && { sleep 10; ws "ls -l $WSA/rdc"; break; }
  done
  ;;
list)
  scp -q $S/rdc_cmp.py "$WH:$WSA/"
  ws "cd $WSA && rm -rf lst && f=${RDC_FILE:-\$(ls -t rdc/*.rdc | head -1)} && HOME=$WSA/home DISPLAY=${CMP_DISPLAY:-:90} RDC_IN=\$f RDC_GLSL=glsl RDC_OUT=lst RDC_LIST=1 \
    timeout 2400 $WC/renderdoc/renderdoc_1.46/bin/qrenderdoc --python $WSA/rdc_cmp.py > qrd.log 2>&1; tail -1 lst/log.txt"
  mkdir -p "$OUT${RDC_TAG:+-$RDC_TAG}"
  scp -q "$WH:$WSA/lst/list.txt" "$WH:$WSA/lst/textures.json" "$WH:$WSA/lst/binds.json" "$OUT${RDC_TAG:+-$RDC_TAG}/"
  ;;
find)
  dart run tools/mcsm/bin/mcsm.dart shaders find "$DATA/../s2" "$OUT${RDC_TAG:+-$RDC_TAG}/list.txt" --out="$1"; shift
  ;;
capture)
  ws "rm -rf $WSA/rdc; mkdir -p $WSA/rdc && [ -d $WSA/home ] || cp -r $MCSM_WS_ROOT/agents/s2d1/home $WSA/home; $WO stop > /dev/null; \
    DXVK_CONFIG='dxvk.enableDescriptorHeap = False; dxvk.enableDescriptorBuffer = False' \
    VK_ADD_IMPLICIT_LAYER_PATH=$WC/renderdoc-layer ENABLE_VULKAN_RENDERDOC_CAPTURE=1 \
    RENDERDOC_CAPFILE=$WSA/rdc/Minecraft2 $WO start" || exit 1
  "${H[@]}" dt $DT
  "${H[@]}" every 'code=if AgentExists("obj_bannersEllie201") and not AgentIsHidden("obj_bannersEllie201") then AgentHide("obj_bannersEllie201", true) AgentSetWorldPos("obj_bannersEllie201", Vector(0, -1000, 0)) end'
  "${H[@]}" debug-start Minecraft201 "Treasure Room Intro" || exit 1
  "${H[@]}" wait "(H.controller_time('Lukas', 'cs_Enter_1') or 0) > 0" 120 || exit 1
  "${H[@]}" pause
  "${H[@]}" seek "H.controller_time('Lukas', 'cs_Enter_1')" ${CMP_T:-3.5} $DT
  [[ -n ${CMP_LUA:-} ]] && "${H[@]}" lua "$(cat "$CMP_LUA")"
  sleep 4
  "${H[@]}" step 1 $DT
  sleep 2
  ws "python3 -I $WC/bin/xkey.py F12 :90"
  for _ in $(seq 1 60); do
    sleep 2
    n=$(ws "ls $WSA/rdc/*.rdc 2>/dev/null | wc -l")
    [[ $n -gt 0 ]] && { sleep 10; ws "ls -l $WSA/rdc"; break; }
  done
  ;;
replay)
  G=${1:?glsl dir}; shift
  ws "rm -rf $WSA/glsl $WSA/cmp && mkdir -p $WSA/glsl"
  scp -q "$G"/* "$WH:$WSA/glsl/"
  scp -q $S/rdc_cmp.py "$WH:$WSA/"
  ws "cd $WSA && f=${RDC_FILE:-\$(ls -t rdc/*.rdc | head -1)} && HOME=$WSA/home DISPLAY=${CMP_DISPLAY:-:90} RDC_IN=\$f RDC_GLSL=glsl RDC_OUT=cmp RDC_ONLY=${RDC_ONLY:-} RDC_SPV=${RDC_SPV:-} \
    timeout 7200 $WC/renderdoc/renderdoc_1.46/bin/qrenderdoc --python $WSA/rdc_cmp.py > qrd.log 2>&1; tail -3 cmp/log.txt"
  O=$OUT${RDC_TAG:+-$RDC_TAG}
  # The list phase's files stay; the last replay's results go.
  mkdir -p "$O" && rm -f "$O"/cmp.json "$O"/log.txt "$O"/*.png
  scp -q -r "$WH:$WSA/cmp/." "$O/"
  ;;
stop)
  ws "$WO stop"
  ;;
xvfb)
  # Our own display for replays, so they need neither the oracle's lock nor its display.
  ws "cd $WSA && (nohup $WC/tools/xvfb/usr/bin/Xvfb ${CMP_DISPLAY:-:95} -screen 0 1280x800x24 -nolisten tcp -noreset > xvfb.log 2>&1 < /dev/null & echo \$! > xvfb.pid); sleep 2; cat xvfb.pid"
  ;;
xvfb-stop)
  ws "cd $WSA && [ -f xvfb.pid ] && kill \$(cat xvfb.pid); rm -f xvfb.pid"
  ;;
clean)
  ws "rm -rf $WSA/rdc $WSA/glsl $WSA/cmp $WSA/qrd.log"
  ;;
*)
  echo "usage: cmp.sh [capture] [replay <glsl dir>] [stop] [clean]" >&2
  exit 2
  ;;
esac
done
