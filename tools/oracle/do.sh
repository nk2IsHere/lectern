#!/bin/bash
# do.sh "<input lines separated by ;>" : run input commands in the VM session
D=$(cd "$(dirname "$0")" && pwd)
lines=$(printf '%s' "$1" | tr ';' '\n')
"$D/vm.sh" "Remove-Item C:\mcsm\oracle\input.done -EA SilentlyContinue; @'
$lines
'@ | Set-Content C:\mcsm\oracle\input.txt; schtasks /run /tn oracle-input | Out-Null; for(\$i=0;\$i -lt 120 -and -not (Test-Path C:\mcsm\oracle\input.done);\$i++){Start-Sleep -m 500}; 'input ok'"
