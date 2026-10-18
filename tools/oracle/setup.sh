#!/bin/bash
# setup.sh : one-time oracle setup in the Windows VM (mcsm-win on home-workstation). Idempotent apart from the copy.
# Copies the S1 install from the workstation into C:\mcsm\oracle\s1 (local to the VM, never committed),
# uploads the VM scripts, registers the scheduled tasks, installs the game's redistributables and clears ASLR.
D=$(cd "$(dirname "$0")" && pwd)
ssh -n -o BatchMode=yes home-workstation 'mkdir -p /mnt/storagelinux/mcsm/oracle/up'
"$D/vm.sh" 'New-Item -ItemType Directory -Force C:\mcsm\oracle | Out-Null; Test-Path C:\mcsm\oracle\s1\GameApp.exe' | grep -q True || \
  ssh -n -o BatchMode=yes home-workstation 'scp -q -o BatchMode=yes -P 2222 -r /mnt/storagelinux/mcsm/s1 mcsm@127.0.0.1:C:/mcsm/oracle/'
"$D/put.sh" "$D"/vm/*
"$D/vm.sh" 'powershell -ExecutionPolicy Bypass -File C:\mcsm\oracle\tasks.ps1 | Out-Null; schtasks /run /tn oracle-redist | Out-Null; for($i=0;$i -lt 60 -and -not (Test-Path C:\mcsm\oracle\redist.log);$i++){Start-Sleep 5}; Get-Content C:\mcsm\oracle\redist.log; powershell -ExecutionPolicy Bypass -File C:\mcsm\oracle\noaslr.ps1'
