#!/bin/bash
# torch_gdb.sh <out dir>: Minecraft2.exe in Fred Town's basement under Jesse's torch (the Ep204 frame dump's start,
# keys and drive: FRAME_START, FRAME_KEYS, FRAME_AGENT, FRAME_CHORE, FRAME_T, FRAME_DRIVE, FRAME_WAIT as
# research/2026-11-03/s2r/oracle/frame.sh takes them), then torch.gdb over six frames while the torch light's
# radius is nudged each frame (so its duster pass would be due): which gathered lights pass the duster gate and
# whether the pass runs. Run from the repo root on the Mac under the coordinator's winelock.sh --s2 <name>.
set -uo pipefail
cd "$(dirname "$0")/../../.."
R=$(pwd)
DATA=${MCSM_MAIN_DATA:-$(cd "$R/../.." && pwd)}
export PATH=$DATA/flutter/bin:$PATH PUB_CACHE=$DATA/pub-cache
. tools/oracle/wine/season2/_s2.sh
H=(dart tools/oracle/harness.dart)
D=research/2026-11-21/e6
WSA=$MCSM_WS_ROOT/agents/${FRAME_WSA:-e6}
OUT=$1
DT=0.0333333
LIGHT=${TORCH_LIGHT:-light_ENV_P_torchLight01}
mkdir -p "$OUT"
G=$WD/prefix/drive_c/mcsm/s2
dll=$(tools/oracle/harness/season2/build.sh) || exit 1
ws "cp -p $G/d3d11.dll $G/d3d11.dll.keep" || exit 1
trap "ws '$WO stop > /dev/null; mv -f $G/d3d11.dll.keep $G/d3d11.dll'" EXIT INT TERM
scp -q $dll $WH:$G/d3d11.dll.new && ws "mv -f $G/d3d11.dll.new $G/d3d11.dll" || exit 1
ws "mkdir -p $WSA && $WO stop > /dev/null; $WO start" || exit 1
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
# TORCH_NUDGE=0: the radius is left alone (does the pass run as the torch moves with Jesse?).
STEP=$([[ ${TORCH_NUDGE:-1} == 0 ]] && echo 0 || echo 0.001)
NUDGE="local a = AgentFind('$LIGHT') if not a then return 'no light' end local p = AgentGetProperties(a) local r = PropertyGet(p, 'EnvLight - Radius') PropertySet(p, 'EnvLight - Radius', r + (math.floor(GetFrameNumber()) % 2 * 2 - 1) * $STEP) return tostring(PropertyGet(p, 'EnvLight - Radius')) .. ' ' .. tostring(PropertyGet(p, 'EnvLight - Enlighten Intensity')) .. ' ' .. tostring(AgentGetWorldPos(a))"
"${H[@]}" lua "$NUDGE" > "$OUT/nudge.txt"
scp -q $D/gdb_s2.sh $D/torch.gdb $WH:$WSA/ || exit 1
ws "rm -rf $WSA/gdb.log $WSA/out; mkdir -p $WSA/out; cd $WSA && MCSM_WINE_INSTANCE=${MCSM_WINE_INSTANCE:-1} MCSM_WINE_S2_DIR=$WD MCSM_WS_ROOT=$MCSM_WS_ROOT ./gdb_s2.sh torch.gdb 600 $WSA/out 6" > "$OUT/gdb.out" 2>&1 &
gpid=$!
for _ in $(seq 1 60); do ws "grep -q 'Breakpoint 1 at' $WSA/gdb.log 2>/dev/null" && break; sleep 2; done
for _ in 1 2 3 4 5 6 7; do
  "${H[@]}" lua "$NUDGE" >> "$OUT/nudge.txt"
  "${H[@]}" --timeout=300 step 1 $DT > /dev/null
done
wait $gpid
scp -q $WH:$WSA/gdb.log "$OUT/torch.log"
scp -q -r $WH:$WSA/out "$OUT/" 2>/dev/null
echo done
