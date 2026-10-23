#!/bin/bash
# start.sh : (re)starts GameApp.exe in the VM's desktop session (no clicks) and waits
# until the harness answers. Kills only the VM's GameApp.
set -euo pipefail
O=$(cd "$(dirname "$0")/.." && pwd)
"$O/vm.sh" 'Get-Process GameApp -EA SilentlyContinue | % { Stop-Process -Id $_.Id -Force }; Start-Sleep 2; schtasks /run /tn oracle-game | Out-Null; "started"'
for i in $(seq 1 60); do
  if dart "$O/harness.dart" status >/dev/null 2>&1; then dart "$O/harness.dart" status; exit 0; fi
  sleep 3
done
echo "the harness did not answer (see C:\\mcsm\\oracle\\harness\\harness.log)" >&2
exit 1
