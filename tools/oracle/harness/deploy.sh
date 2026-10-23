#!/bin/bash
# deploy.sh [--remove] : builds the harness and puts it in the VM's game folder as
# C:\mcsm\oracle\s1\d3d9.dll (the VM copy only; never the installs on the Mac or
# the workstation). The game must be restarted to load it (boot.sh or start.sh);
# --remove takes it out again (the game then runs as before).
set -euo pipefail
O=$(cd "$(dirname "$0")/.." && pwd)
if [[ "${1:-}" == "--remove" ]]; then
  "$O/vm.sh" 'Get-Process GameApp -EA SilentlyContinue | % { Stop-Process -Id $_.Id -Force }; Start-Sleep 1; Remove-Item C:\mcsm\oracle\s1\d3d9.dll -EA SilentlyContinue; "removed"'
  exit 0
fi
dll=$("$O/harness/build.sh")
"$O/put.sh" "$dll" || true  # put.sh ends in a grep that fails on no output
"$O/vm.sh" 'Get-Process GameApp -EA SilentlyContinue | % { Stop-Process -Id $_.Id -Force }; Start-Sleep 1; Move-Item -Force C:\mcsm\oracle\d3d9.dll C:\mcsm\oracle\s1\d3d9.dll; New-Item -ItemType Directory -Force C:\mcsm\oracle\harness | Out-Null; Get-Item C:\mcsm\oracle\s1\d3d9.dll | % { "deployed {0} bytes" -f $_.Length }'
