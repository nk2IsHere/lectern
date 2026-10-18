#!/bin/bash
# run.sh <script.cdb> "<input lines;...>" : attach cdb with the script, play the input, detach, fetch the log named like the script
. "$(dirname "$0")/_vm.sh"
D=$(cd "$(dirname "$0")" && pwd); s=$1; b=$(basename "$s" .cdb)
"$D/vm.sh" "'C:\mcsm\oracle\\$b.cdb' | Set-Content C:\mcsm\oracle\cdbscript.txt; Remove-Item C:\mcsm\oracle\\$b.log -EA SilentlyContinue; schtasks /run /tn oracle-cdb | Out-Null; Start-Sleep 7; Get-Content C:\mcsm\oracle\cdb.out -Tail 1"
"$D/do.sh" "$2"
# The stop script replaces ctl.cdb in one step (ReplaceFile): a plain copy
# leaves it missing for a moment, and if the PeekMessageW breakpoint runs it
# then, cdb stops at its prompt with the game frozen under it.
"$D/vm.sh" "Copy-Item C:\mcsm\oracle\ctl_stop.cdb C:\mcsm\oracle\ctl.tmp -Force; for(\$i=0;\$i -lt 40;\$i++){ try { [IO.File]::Replace('C:\mcsm\oracle\ctl.tmp','C:\mcsm\oracle\ctl.cdb',[NullString]::Value); break } catch { Start-Sleep -m 50 } }; Start-Sleep 4; Get-Content C:\mcsm\oracle\cdb.out -Tail 1"
ssh -n home-workstation "scp -q -P $P mcsm@127.0.0.1:C:/mcsm/oracle/$b.log $W/$b.log" 2>/dev/null; scp -q home-workstation:$W/$b.log "${OUT:-.}/"
