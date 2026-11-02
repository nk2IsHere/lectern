#!/bin/bash
# dt.sh <seconds> : give the game a fixed frame dt (the float the frame tick uses instead of the wall time whenever
# it is > 0; formats/telltale/engine-api/frame.md "The frame dt"); 0 restores wall-clock time. A short cdb attach writes it and detaches.
# Slow motion for screenshots: dt.sh 0.001 makes ~25 frames/s of WARP play 0.025 game s per wall second.
. "$(dirname "$0")/_vm.sh"
D=$(cd "$(dirname "$0")" && pwd)
hex=$(python3 -c "import struct,sys; print(struct.pack('>f', float(sys.argv[1])).hex())" "$1")
t=$(mktemp -d); printf 'ed {{fixed_dt}} %s\n.echo DT %s\n.detach\n' "$hex" "$1" > $t/dt.cdb
"$D/put.sh" $t/dt.cdb; rm -rf $t
"$D/vm.sh" "'C:\mcsm\oracle\dt.cdb' | Set-Content C:\mcsm\oracle\cdbscript.txt; schtasks /run /tn oracle-cdb | Out-Null; Start-Sleep 6; Get-Content C:\mcsm\oracle\cdb.out -Tail 2; Start-Sleep 2; Get-Process cdb -EA SilentlyContinue | % { Stop-Process -Id \$_.Id -Force }"
