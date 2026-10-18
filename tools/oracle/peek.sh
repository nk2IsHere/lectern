#!/bin/bash
# peek.sh <file.cdb> : run a cdb script non-invasively (-pv, vm/cdbpv.ps1) on the live game and print its output.
# The script must end with q. Reads and writes memory without breakpoints (searches, dumps, patches).
. "$(dirname "$0")/_vm.sh"
D=$(cd "$(dirname "$0")" && pwd)
"$D/put.sh" "$1"
"$D/vm.sh" "powershell -NoProfile -ExecutionPolicy Bypass -File C:\mcsm\oracle\cdbpv.ps1 C:\mcsm\oracle\\$(basename "$1"); Get-Content C:\mcsm\oracle\cdbpv.out"
