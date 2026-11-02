#!/bin/bash
# setup.sh : one-time oracle setup in the Windows VM (mcsm-win on the workstation). Idempotent apart from the copy.
# Copies the S1 install from the workstation into C:\mcsm\oracle\s1 (local to the VM, never committed),
# uploads the VM scripts, registers the scheduled tasks, installs the game's redistributables and clears ASLR.
. "$(dirname "$0")/_vm.sh"
# The VM account's password registers the background cdb task (vm/tasks.ps1);
# it comes from the private secrets (MCSM_VM_PASS), never from the tree.
mcsm_need MCSM_VM_PASS
ps_quote() { local v=${1//\'/\'\'}; printf "'%s'" "$v"; }   # a PowerShell single-quoted string
D=$(cd "$(dirname "$0")" && pwd)
ssh -n -o BatchMode=yes $H "mkdir -p $W/up"
"$D/vm.sh" 'New-Item -ItemType Directory -Force C:\mcsm\oracle | Out-Null; Test-Path C:\mcsm\oracle\s1\GameApp.exe' | grep -q True || \
  ssh -n -o BatchMode=yes $H "scp -q -o BatchMode=yes -P $P -r $MCSM_WS_ROOT/s1 $U@127.0.0.1:C:/mcsm/oracle/"
"$D/put.sh" "$D"/vm/*
"$D/vm.sh" 'powershell -ExecutionPolicy Bypass -File C:\mcsm\oracle\tasks.ps1 -User '"$(ps_quote "$U")"' -Pass '"$(ps_quote "$MCSM_VM_PASS")"' | Out-Null; schtasks /run /tn oracle-redist | Out-Null; for($i=0;$i -lt 60 -and -not (Test-Path C:\mcsm\oracle\redist.log);$i++){Start-Sleep 5}; Get-Content C:\mcsm\oracle\redist.log; powershell -ExecutionPolicy Bypass -File C:\mcsm\oracle\noaslr.ps1'
