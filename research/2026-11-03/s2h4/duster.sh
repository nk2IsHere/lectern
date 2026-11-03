#!/bin/bash
# duster.sh : the GPU duster pass's inputs and output from the S2 oracle. Cave
# Wonders from its debug start; its enabled shadowed (Shadow Type 2) point
# and spot lights fed to Enlighten (Enlighten Intensity 1, as
# light_ENV_P_lightSpill01 ships); a RenderDoc capture of a frame;
# rdc_duster.py over it on the workstation; everything fetched to <out>. Run
# from the repo root on the Mac under the coordinator's
# winelock.sh --s2 <name> <this script> <out>.
set -uo pipefail
cd "$(dirname "$0")/../../.."
R=$(pwd)
DATA=${MCSM_MAIN_DATA:-$(cd "$R/../.." && pwd)}
export PATH=$DATA/flutter/bin:$PATH PUB_CACHE=$DATA/pub-cache
. tools/oracle/wine/season2/_s2.sh
H=(dart tools/oracle/harness.dart)
S=research/2026-11-03/s2h4
WSA=$MCSM_WS_ROOT/agents/s2h4
WC=$MCSM_WS_ROOT/agents/winecle
OUT=$1
DT=0.0333333
LIGHT=${DUSTER_LIGHT:-light_ENV_P_TunnelPoint05}
mkdir -p "$OUT"
# qrenderdoc's first-run dialog blocks a script unless its config opts out.
printf '%s\n' '{"rdocConfigData": 1, "Analytics_TotalOptOut": true, "CheckUpdate_AllowChecks": false, "Tips_HasSeenFirst": true}' \
  | ws "mkdir -p $WSA/rdc $WSA/home/.local/share/qrenderdoc && cat > $WSA/home/.local/share/qrenderdoc/UI.config" || exit 1
ws "rm -f $WSA/rdc/*; $WO stop > /dev/null; \
  DXVK_CONFIG='dxvk.enableDescriptorHeap = False; dxvk.enableDescriptorBuffer = False' \
  VK_ADD_IMPLICIT_LAYER_PATH=$WC/renderdoc-layer ENABLE_VULKAN_RENDERDOC_CAPTURE=1 \
  RENDERDOC_CAPFILE=$WSA/rdc/Minecraft2 $WO start" || exit 1
"${H[@]}" dt $DT
"${H[@]}" --timeout=300 debug-start Minecraft201 "Cave Wonders" || { ws "$WO stop"; exit 1; }
"${H[@]}" wait "SceneIsActive('adv_caveWonders.scene')" 300 || { ws "$WO stop"; exit 1; }
"${H[@]}" step 90 $DT > /dev/null
"${H[@]}" lua 'local out = {}
for _, a in pairs(SceneGetAgents("adv_caveWonders.scene") or {}) do
  local p = AgentGetProperties(a)
  if PropertyExists(p, "EnvLight - Type") and PropertyGet(p, "EnvLight - Type") < 2
    and PropertyGet(p, "EnvLight - Shadow Type") == 2 and PropertyGet(p, "EnvLight - Enabled") then
    PropertySet(p, "EnvLight - Enlighten Intensity", 1)
    table.insert(out, AgentGetName(a))
  end
end
return table.concat(out, " ")' > "$OUT/lua.txt"
"${H[@]}" step 30 $DT > /dev/null
# A shadowed light's dusters run when it first enters the gather, then again
# only when its radius, cone, shadow or enable state changes (moving the agent
# does not re-arm them); the light's radius is nudged every frame around the
# capture so the captured frame dispatches.
k=0
nudge() {
  k=$((k + 1))
  "${H[@]}" lua "local p = AgentGetProperties(AgentFindInScene('$LIGHT', 'adv_caveWonders.scene'))
local r = PropertyGet(p, 'EnvLight - Radius')
PropertySet(p, 'EnvLight - Radius', r + ($k % 2 * 2 - 1) * 0.001)
return PropertyGet(p, 'EnvLight - Radius')" >> "$OUT/moves.txt"
  "${H[@]}" step 1 $DT > /dev/null
}
for _ in 1 2 3 4 5; do nudge; done
before=$(ws "ls $WSA/rdc 2>/dev/null | wc -l")
ws "python3 -I $WC/bin/xkey.py F12 :90"
ok=0
for _ in $(seq 1 60); do
  nudge
  sleep 2
  if [[ $(ws "ls $WSA/rdc 2>/dev/null | wc -l") -gt $before ]]; then ok=1; sleep 8; break; fi
done
ws "$WO stop"
[[ $ok == 1 ]] || { echo "no capture" >&2; exit 1; }
scp -q $S/rdc_duster.py "$WH:$WSA/"
ws "cd $WSA && f=\$(ls -t rdc/*.rdc | head -1) && rm -rf dust && mkdir -p dust && HOME=$WSA/home DISPLAY=:90 \
  RDC_IN=\$f RDC_OUT=dust timeout 1500 $WC/renderdoc/renderdoc_1.46/bin/qrenderdoc --python $WSA/rdc_duster.py \
  > dust/qrd.log 2>&1; cat dust/log.txt; du -sh dust"
scp -q -r "$WH:$WSA/dust/." "$OUT/" || true
echo done
