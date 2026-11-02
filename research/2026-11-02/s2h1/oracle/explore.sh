#!/bin/zsh
# First look at adv_beaconTownOutskirts in the S2 oracle: debug start, lights, state.
# Run under: data/work/coordinator/winelock.sh --s2 s2h1 explore.sh
cd /Users/nk2/Desktop/mcsm
source tools/toolchain/env.sh >/dev/null 2>&1
H=(dart tools/oracle/harness.dart)
D=${0:A:h}
O=data/evidence/s2h1/oracle/explore
mkdir -p $O
tools/oracle/wine/season2/start.sh || exit 1
$H dt 0.0333333
$H debug-start Minecraft201 "Beacon Town Outskirts" || exit 1
$H wait "SceneIsActive('adv_beaconTownOutskirts.scene')" 180
$H pause
$H lua "$(cat $D/s2h.lua)"
$H lua 'return S2H.lights("adv_beaconTownOutskirts.scene")' > $O/lights.json
$H lua 'return S2H.lights("adv_beaconTownOutskirts.scene", "[Ee]nlighten")' > $O/enlighten.json
$H lua 'return RenderGetFeatureEnabled and RenderGetFeatureEnabled(11), GetFrameNumber(), GetTotalTime()' > $O/feature.json
$H state > $O/state.json
$H h chores > $O/chores.json
$H dialog > $O/dialog.json
$H shot 'C:\mcsm\s2h1\explore0.png'
$H step 60 0.0333333
$H shot 'C:\mcsm\s2h1\explore1.png'
$H fetch 'C:\mcsm\s2h1' $O/shots
tools/oracle/wine/season2/stop.sh
