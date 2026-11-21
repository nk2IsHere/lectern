#!/bin/bash
# torch_rdc.sh <out dir>: Minecraft2.exe in Fred Town's basement under Jesse's torch (the drive and
# keys of torch_gdb.sh, FRAME_* as research/2026-11-03/s2r/oracle/frame.sh takes them), captured with
# RenderDoc a few frames after the seek (so the torch's duster words are in the solve), and the
# frame's Enlighten maps written out by rdc_enlmaps.py on our own Xvfb (FRAME_DISPLAY, default :98).
# Run from the repo root on the Mac under the coordinator's winelock.sh --s2 <name>.
set -uo pipefail
cd "$(dirname "$0")/../../.."
R=$(pwd)
DATA=${MCSM_MAIN_DATA:-$(cd "$R/../.." && pwd)}
export PATH=$DATA/flutter/bin:$PATH PUB_CACHE=$DATA/pub-cache
. tools/oracle/wine/season2/_s2.sh
H=(dart tools/oracle/harness.dart)
D=research/2026-11-21/e6
WSA=$MCSM_WS_ROOT/agents/${FRAME_WSA:-e6}
WC=$MCSM_WS_ROOT/agents/winecle
OUT=$1
DT=0.0333333
DISP=${FRAME_DISPLAY:-:98}
mkdir -p "$OUT"
trap "ws '$WO stop > /dev/null'" EXIT INT TERM
ws "rm -rf $WSA/rdc; mkdir -p $WSA/rdc && [ -d $WSA/home ] || cp -r $MCSM_WS_ROOT/agents/s2d1/home $WSA/home; $WO stop > /dev/null; \
  DXVK_CONFIG='dxvk.enableDescriptorHeap = False; dxvk.enableDescriptorBuffer = False' \
  VK_ADD_IMPLICIT_LAYER_PATH=$WC/renderdoc-layer ENABLE_VULKAN_RENDERDOC_CAPTURE=1 \
  RENDERDOC_CAPFILE=$WSA/rdc/Minecraft2 $WO start" || exit 1
"${H[@]}" dt $DT
"${H[@]}" lua 'H.keep("drive step", 0) PropertySet("module_walk_animator.prop", "Idle Force Start", 0) return true'
EVERY="if not rawget(_G, \"S2R_FI\") then S2R_FI = true PropertySet(\"module_walk_animator.prop\", \"Idle Force Start\", 0) end $(python3 research/2026-11-04/s2g1/drive_lua.py "$FRAME_DRIVE")"
"${H[@]}" every "code=$EVERY"
CT="H.controller_time('$FRAME_AGENT', '$FRAME_CHORE')"
"${H[@]}" h switch "Minecraft204"
"${H[@]}" wait 'SubProject_GetCurrent() == "Minecraft204" and H.debug_count() > 0' 180 || exit 1
"${H[@]}" lua "for i = 1, 255 do local n, v = debug.getupvalue(DebugMenu_AddButton, i) if n == \"mSubMenus\" then for _, b in ipairs(v[\"ui_debug_buttonParent\"].buttonInfo) do if b.Text == \"$FRAME_START\" then b.Command = (b.Command or \"\") .. \" \" .. [[${FRAME_KEYS:-}]] return b.Command end end end if not n then break end end return \"no button\""
"${H[@]}" debug-start Minecraft204 "$FRAME_START" || exit 1
"${H[@]}" wait "($CT or 0) > 0" ${FRAME_WAIT:-300} || exit 1
"${H[@]}" pause
"${H[@]}" seek "$CT" ${FRAME_T:-1.3} $DT
"${H[@]}" --timeout=300 step 6 $DT > /dev/null
"${H[@]}" lua "local a = AgentFind('light_ENV_P_torchLight01') return tostring(AgentGetWorldPos(a)) .. ' ' .. tostring(PropertyGet(AgentGetProperties(a), 'EnvLight - Radius'))" > "$OUT/light.txt"
ws "python3 -I $WC/bin/xkey.py F12 :$((89 + INST))"
"${H[@]}" --timeout=300 step 1 $DT > /dev/null
ok=0
for _ in $(seq 1 60); do
  sleep 2
  n=$(ws "ls $WSA/rdc/*.rdc 2>/dev/null | wc -l")
  [[ $n -gt 0 ]] && { sleep 10; ok=1; break; }
done
[[ $ok == 1 ]] || { echo "no RenderDoc file after 120 s" >&2; exit 1; }
ws "$WO stop > /dev/null"
scp -q $D/rdc_enlmaps.py "$WH:$WSA/"
ws "cd $WSA && rm -rf maps xvfb.log && (nohup $WC/tools/xvfb/usr/bin/Xvfb $DISP -screen 0 1280x800x24 -nolisten tcp -noreset > xvfb.log 2>&1 < /dev/null & echo \$! > xvfb.pid); sleep 2; \
  f=\$(ls -t rdc/*.rdc | head -1) && HOME=$WSA/home DISPLAY=$DISP RDC_IN=\$f RDC_OUT=maps \
  timeout 1200 $WC/renderdoc/renderdoc_1.46/bin/qrenderdoc --python $WSA/rdc_enlmaps.py > qrd.log 2>&1; \
  kill \$(cat xvfb.pid); rm -f xvfb.pid; cat maps/log.txt"
ws "cd $WSA && tar cf - maps" | tar xf - -C "$OUT"
ws "rm -rf $WSA/rdc $WSA/maps $WSA/qrd.log"
echo done
