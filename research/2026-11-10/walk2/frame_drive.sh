#!/bin/bash
# frame_drive.sh: frame.sh's RenderDoc capture of one S2 frame, reached from a
# debug start by a drive script instead of a chore seek: the drive's steps
# (DRIVE, a drive.json; research/2026-11-04/s2g1/drive_lua.py) and choice 1 at
# every choice run after each frame, the run waits for FRAME_WAIT (a Lua
# condition), steps FRAME_STEPS more frames and captures the next. Run from
# the repo root on the Mac under the S2 lock:
#   winelock.sh --s2 <name> research/2026-11-10/walk2/frame_drive.sh capture stop
#   research/2026-11-10/walk2/frame_drive.sh xvfb state fetch xvfb-stop clean
# FRAME_START (default "Beacon Town - Freewalk"), FRAME_TAG (out dir under
# data/evidence/s2r/oracle), FRAME_WAIT_T (the wait's bound in seconds,
# default 900), FRAME_EVENTS=1 (the run's events into the fetched folder),
# FRAME_AT (a Lua expression: step on after the wait to capture that frame).
set -uo pipefail
cd "$(dirname "$0")/../../.."
R=$(pwd)
DATA=${MCSM_MAIN_DATA:-$(cd "$R/../.." && pwd)}
export PATH=$DATA/flutter/bin:$PATH PUB_CACHE=$DATA/pub-cache
. tools/oracle/wine/season2/_s2.sh
H=(dart tools/oracle/harness.dart)
S=research/2026-11-03/s2r/oracle
WSA=$MCSM_WS_ROOT/agents/s2r
WC=$MCSM_WS_ROOT/agents/winecle
TAG=${FRAME_TAG:-walk2}
OUT=$DATA/evidence/s2r/oracle/$TAG
CW="C:\\mcsm\\oracle\\harness\\s2r_$TAG"
DT=0.033333335
DISP=${FRAME_DISPLAY:-:96}
mkdir -p "$OUT"
DRIVE_LUA=$(python3 research/2026-11-04/s2g1/drive_lua.py "${DRIVE:-}")
PICK='local on = #H.choices() > 0 and H.imap_active("Dialog") if on then S2W_R = (rawget(_G, "S2W_R") or 0) + 1 if S2W_R == 2 then H.click("ui_dialog_mouse1") end else S2W_R = 0 end'
BANNER='if AgentExists("obj_bannersEllie201") and not AgentIsHidden("obj_bannersEllie201") then AgentHide("obj_bannersEllie201", true) AgentSetWorldPos("obj_bannersEllie201", Vector(0, -1000, 0)) end'
while [[ $# -gt 0 ]]; do
ph=$1; shift
case $ph in
capture)
  # The harness DLL of this tree (H.keep, H.kept), swapped in for the run
  # and the shared one put back after it, as run_frames.sh does.
  G=$MCSM_WS_ROOT/agents/winecle-s2/prefix/drive_c/mcsm/s2
  dll=$(tools/oracle/harness/season2/build.sh) || exit 1
  ws "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
  trap "ws 'mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
  scp -q $dll $WH:$G/d3d11.dll.new && ws "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
  ws "rm -rf $WSA/rdc; mkdir -p $WSA/rdc && [ -d $WSA/home ] || cp -r $MCSM_WS_ROOT/agents/s2d1/home $WSA/home; $WO stop > /dev/null; \
    DXVK_CONFIG='dxvk.enableDescriptorHeap = False; dxvk.enableDescriptorBuffer = False' \
    VK_ADD_IMPLICIT_LAYER_PATH=$WC/renderdoc-layer ENABLE_VULKAN_RENDERDOC_CAPTURE=1 \
    RENDERDOC_CAPFILE=$WSA/rdc/Minecraft2 $WO start" || exit 1
  "${H[@]}" dt $DT
  "${H[@]}" lua 'H.keep("drive step", 0) return true'
  "${H[@]}" every "code=$BANNER $PICK $DRIVE_LUA"
  [[ -n ${FRAME_EVENTS:-} ]] && "${H[@]}" events.log "path=$CW\\events.jsonl"
  "${H[@]}" debug-start Minecraft201 "${FRAME_START:-Beacon Town - Freewalk}" || exit 1
  "${H[@]}" wait "${FRAME_WAIT}" ${FRAME_WAIT_T:-900} || exit 1
  "${H[@]}" pause
  [[ -n ${FRAME_STEPS:-} ]] && "${H[@]}" step "$FRAME_STEPS" $DT
  if [[ -n ${FRAME_AT:-} ]]; then
    # The frame the wait landed on follows the wall clock: step on to
    # FRAME_AT (a Lua expression for the frame number to capture).
    n=$("${H[@]}" lua "return (${FRAME_AT}) - GetFrameNumber() - 1" | tr -dc '0-9-')
    [[ $n -gt 0 ]] && "${H[@]}" step "$n" $DT
  fi
  "${H[@]}" lua 'local p = AgentGetWorldPos("Jesse") return GetFrameNumber(), Game_GetMode() and Game_GetMode().name, p.x, p.y, p.z' > "$OUT/state.json"
  sleep 4
  "${H[@]}" capture "$CW" 1 - "return GetFrameNumber()"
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
  ;;
stop|xvfb|state|fetch|xvfb-stop|clean)
  FRAME_TAG=$TAG $S/frame.sh "$ph" || exit 1
  ;;
*)
  echo "usage: frame_drive.sh [capture] [stop] [xvfb] [state] [fetch] [xvfb-stop] [clean]" >&2
  exit 2
  ;;
esac
done
