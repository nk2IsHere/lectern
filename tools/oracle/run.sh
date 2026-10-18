#!/bin/bash
# run.sh <script.cdb> "<input lines;...>" : attach cdb with the script, play the input, detach, fetch the log named like the script
D=$(cd "$(dirname "$0")" && pwd); s=$1; b=$(basename "$s" .cdb)
"$D/vm.sh" "'C:\mcsm\oracle\\$b.cdb' | Set-Content C:\mcsm\oracle\cdbscript.txt; Remove-Item C:\mcsm\oracle\\$b.log -EA SilentlyContinue; schtasks /run /tn oracle-cdb | Out-Null; Start-Sleep 7; Get-Content C:\mcsm\oracle\cdb.out -Tail 1"
"$D/do.sh" "$2"
"$D/vm.sh" "Copy-Item C:\mcsm\oracle\ctl_stop.cdb C:\mcsm\oracle\ctl.cdb -Force; Start-Sleep 4; Get-Content C:\mcsm\oracle\cdb.out -Tail 1"
ssh -n home-workstation "scp -q -P 2222 mcsm@127.0.0.1:C:/mcsm/oracle/$b.log /mnt/storagelinux/mcsm/oracle/$b.log" 2>/dev/null; scp -q home-workstation:/mnt/storagelinux/mcsm/oracle/$b.log "${OUT:-.}/"
