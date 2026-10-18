#!/bin/bash
# boot.sh : (re)start GameApp.exe in the VM session and click through to the Episode 101 debug page
# (title -> "Not Now" -> F1 debug menu -> Projects -> Minecraft101). Kills only the VM's GameApp.
D=$(cd "$(dirname "$0")" && pwd)
"$D/vm.sh" 'Get-Process GameApp -EA SilentlyContinue | % { Stop-Process -Id $_.Id -Force }; Start-Sleep 2; schtasks /run /tn oracle-game | Out-Null; Start-Sleep 25; "started"'
"$D/do.sh" "$(tr '\n' ';' < "$D/vm/boot.txt")"
