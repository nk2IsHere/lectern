#!/bin/bash
# gdb.sh <script.gdb> [timeout s] : runs a gdb script on the Wine oracle's
# game through winedbg's gdb proxy and prints its log (scripts in
# tools/oracle/wine/gdb/, copied up first). Example: gdb.sh gdb/vis.gdb 60
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
. "$D/_wine.sh"
f=$1; [[ -f $f ]] || f=$D/gdb/$1
n=$(basename "$f" .gdb)
# Exe addresses are {{name}} in the scripts, expanded from the exe data file.
python3 "$D/../exe_names.py" GameApp.exe "$f" | ws "cat > $WD/bin/$n.gdb"
ws "$WO gdb $WD/bin/$n.gdb ${2:-120} && cat $WL/gdb-$n.log"
