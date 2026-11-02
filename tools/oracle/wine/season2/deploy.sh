#!/bin/bash
# deploy.sh : builds the S2 harness DLL on the Mac and puts it in the S2 Wine
# oracle's game folder (C:\mcsm\s2\d3d11.dll in the prefix on the workstation),
# with wine-oracle-s2.sh in $MCSM_WINE_S2_DIR/bin. Files are replaced by
# rename, so a running game keeps the copy it has open; it picks up the new
# DLL at its next start.
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_s2.sh"
dll=$("$D/../../harness/season2/build.sh")
G=$WD/prefix/drive_c/mcsm/s2
ws "mkdir -p $WD/bin/.up"
scp -q "$D/wine-oracle-s2.sh" "home-workstation:$WD/bin/.up/"
scp -q "$dll" "home-workstation:$WD/bin/.up/d3d11.dll"
ws "cd $WD/bin/.up && chmod +x wine-oracle-s2.sh && mv wine-oracle-s2.sh ../ && mv d3d11.dll $G/d3d11.dll && ls -l $G/d3d11.dll"
