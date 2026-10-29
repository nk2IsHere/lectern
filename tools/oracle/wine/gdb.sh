#!/bin/bash
# gdb.sh <script.gdb> [timeout s] : runs a gdb script on the Wine oracle's
# game through winedbg's gdb proxy and prints its log (scripts in
# tools/oracle/wine/gdb/, copied up first). Example: gdb.sh gdb/vis.gdb 60
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_wine.sh"
f=$1; [[ -f $f ]] || f=$D/gdb/$1
scp -q "$f" "home-workstation:$WD/bin/"
n=$(basename "$f" .gdb)
ws "$WO gdb $WD/bin/$n.gdb ${2:-120} && cat $WD/logs/gdb-$n.log"
