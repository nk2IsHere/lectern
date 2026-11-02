#!/bin/bash
# deploy.sh : builds the harness DLL on the Mac and puts it in the Wine
# oracle's game folder (C:\mcsm\oracle\s1\d3d9.dll in instance 1's prefix on
# the workstation; instances 2-3 link to that install), with wine-oracle.sh
# and the gdb scripts in $MCSM_WINE_DIR/bin. Files are replaced by rename, so
# games and scripts running in other instances keep the old copies they have
# open; a game picks up the new DLL at its next start (2 s). The install is
# read-only (the game writes there only crash dumps): the folder is made
# writable just for the rename.
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_wine.sh"
dll=$("$D/../harness/build.sh")
G=$WD/prefix/drive_c/mcsm/oracle/s1
ws "mkdir -p $WD/bin/.up"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
for g in "$D"/gdb/*.gdb; do python3 "$D/../exe_names.py" GameApp.exe "$g" > "$t/$(basename "$g")"; done
scp -q "$D/wine-oracle.sh" "$t"/*.gdb "$D"/xkey.py "$D"/d3d9_frame.py "$WH:$WD/bin/.up/"
scp -q "$dll" "$WH:$WD/bin/.up/d3d9.dll"
ws "cd $WD/bin/.up && chmod +x wine-oracle.sh && for f in wine-oracle.sh *.gdb xkey.py d3d9_frame.py; do mv \$f ../\$f; done &&
  chmod u+w $G && chmod a-w d3d9.dll && mv d3d9.dll $G/d3d9.dll && chmod a-w $G && ls -l $G/d3d9.dll"
