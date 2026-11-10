#!/bin/bash
# beam_probe.sh: the S2 oracle's state of BeaconTown's beacon beams and light
# environment keys in the free walk (debug start "Beacon Town - Freewalk"),
# when the walk starts and 60 frames later. Run from the repo root on the Mac:
#   data/work/coordinator/winelock.sh --s2 <name> research/2026-11-10/stripes/beam_probe.sh
# Writes data/evidence/stripes/oracle/beams.log.
set -uo pipefail
cd "$(dirname "$0")/../../.."
R=$(pwd)
DATA=${MCSM_MAIN_DATA:-$(cd "$R/../.." && pwd)}
export PATH=$DATA/flutter/bin:$PATH PUB_CACHE=$DATA/pub-cache
. tools/oracle/wine/season2/_s2.sh
H=(dart tools/oracle/harness.dart)
OUT=$DATA/evidence/stripes/oracle
DT=0.033333335
mkdir -p "$OUT"
Q='local out = {} for i = 1, 9 do local n = "obj_beamBeaconNonSegmented20" .. i local a = AgentFind(n) if a then out[#out + 1] = n .. " hidden=" .. tostring(AgentIsHidden(a)) .. " visible=" .. tostring(AgentGetProperty(a, "Runtime: Visible")) end end local s = AgentFind("adv_beaconTown.scene") if s then out[#out + 1] = "auto=" .. tostring(AgentGetProperty(s, "LightEnv Shadow Auto Depth Bounds")) .. " max=" .. tostring(AgentGetProperty(s, "LightEnv Shadow Max Distance")) end return table.concat(out, "; ")'
ws "$WO stop > /dev/null; $WO start" || exit 1
"${H[@]}" dt $DT
"${H[@]}" debug-start Minecraft201 "Beacon Town - Freewalk" || { ws "$WO stop"; exit 1; }
"${H[@]}" wait 'Game_GetMode() ~= nil and Game_GetMode().name == "Navigate" and ScriptManagerGetCurrentScriptName() == "BeaconTown.lua"' 600 || { ws "$WO stop"; exit 1; }
"${H[@]}" pause
{ echo "walk start:"; "${H[@]}" lua "$Q"; } > "$OUT/beams.log"
"${H[@]}" step 60 $DT
{ echo "60 frames on:"; "${H[@]}" lua "$Q"; } >> "$OUT/beams.log"
ws "$WO stop"
cat "$OUT/beams.log"
