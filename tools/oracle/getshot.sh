#!/bin/bash
# getshot.sh <local.png> : screenshot of the VM session
. "$(dirname "$0")/_vm.sh"
D=$(cd "$(dirname "$0")" && pwd)
"$D/vm.sh" 'Remove-Item C:\mcsm\oracle\shot.png -ErrorAction SilentlyContinue; schtasks /run /tn oracle-shot | Out-Null; for($i=0;$i -lt 30 -and -not (Test-Path C:\mcsm\oracle\shot.png);$i++){Start-Sleep -m 500}; Start-Sleep -m 500; "ok"' >/dev/null
ssh -o BatchMode=yes home-workstation "scp -q -P $P mcsm@127.0.0.1:C:/mcsm/oracle/shot.png $W/shot.png" 2>/dev/null
scp -q home-workstation:$W/shot.png "$1"
