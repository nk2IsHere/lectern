#!/bin/bash
# deploy.sh : builds the harness DLL on the Mac and puts it in the Wine
# oracle's game folder (C:\mcsm\oracle\s1\d3d9.dll in the prefix on the
# workstation), with wine-oracle.sh and the gdb scripts in $MCSM_WINE_DIR/bin.
# The running game keeps the old DLL until `start.sh` (2 s).
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_wine.sh"
dll=$("$D/../harness/build.sh")
ws "mkdir -p $WD/bin"
scp -q "$D/wine-oracle.sh" "$D"/gdb/*.gdb "home-workstation:$WD/bin/"
scp -q "$dll" "home-workstation:$WD/prefix/drive_c/mcsm/oracle/s1/d3d9.dll"
ws "chmod +x $WO; ls -l $WD/prefix/drive_c/mcsm/oracle/s1/d3d9.dll"
