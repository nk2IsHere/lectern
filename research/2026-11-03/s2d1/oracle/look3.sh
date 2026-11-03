#!/bin/bash
# look3.sh : which lights make the treasure-room view (cs_Enter_1 = 3.567 s, one 1/30 s step after
# the 3.533 s view): three cold runs of the same moment (frames repeat byte for byte across launches),
# one plain, one with light_ENV_D_KEY's intensity at 0 and one with every other EnvLight's at 0,
# each set before the last step. Run from the repo root on the Mac:
#   data/work/coordinator/winelock.sh --s2 s2d1 research/2026-11-03/s2d1/oracle/look3.sh
set -uo pipefail
cd "$(dirname "$0")/../../../.."
R=$(pwd)
DATA=${MCSM_MAIN_DATA:-$(cd "$R/../.." && pwd)}
export PATH=$DATA/flutter/bin:$PATH PUB_CACHE=$DATA/pub-cache
H=(dart tools/oracle/harness.dart)
S=research/2026-11-03/s2d1/oracle
OUT=$DATA/evidence/s2d1/oracle3
CW='C:\mcsm\oracle\harness\s2d1c'
DT=0.0333333
SCENE=adv_orderHallTreasureRoom201.scene
mkdir -p "$OUT"
for run in plain keyoff othersoff; do
  "${H[@]}" restart || exit 1
  "${H[@]}" dt $DT
  "${H[@]}" every 'code=if AgentExists("obj_bannersEllie201") and not AgentIsHidden("obj_bannersEllie201") then AgentHide("obj_bannersEllie201", true) AgentSetWorldPos("obj_bannersEllie201", Vector(0, -1000, 0)) end'
  "${H[@]}" debug-start Minecraft201 "Treasure Room Intro" || exit 1
  "${H[@]}" wait "(H.controller_time('Lukas', 'cs_Enter_1') or 0) > 0" 120 || exit 1
  "${H[@]}" pause
  "${H[@]}" lua "$(cat research/2026-11-02/s2h1/oracle/s2h.lua)"
  "${H[@]}" lua "$(cat $S/look2.lua)"
  "${H[@]}" seek "H.controller_time('Lukas', 'cs_Enter_1')" 3.5 $DT
  "${H[@]}" step 1 $DT
  sleep 4
  case $run in
  keyoff) "${H[@]}" lua 'PropertySet(AgentGetProperties("light_ENV_D_KEY"), "EnvLight - Intensity", 0) return 1' ;;
  othersoff) "${H[@]}" lua "local n = L2.scaleEnv('$SCENE', 0) PropertySet(AgentGetProperties('light_ENV_D_KEY'), 'EnvLight - Intensity', 1.25) return n" ;;
  esac
  "${H[@]}" capture "$CW\\$run" 1 - "return H.controller_time('Lukas', 'cs_Enter_1')"
  "${H[@]}" step 1 $DT
  "${H[@]}" capture-stop
  "${H[@]}" capture-flush
done
"${H[@]}" fetch "$CW" "$OUT"
