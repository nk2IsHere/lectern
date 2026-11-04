#!/bin/zsh
# The oracle's idle phases for a comparison run (testing.md "Idle phases"):
# run.sh <harness script> <out dir> PIN_AT=<chore file> [VAR=value ...]
# runs the script with IDLE_PINS (idle_pins.lua joined into one line),
# PIN_FRAMES (30) and PIN_DT (0.033333335) in its environment; the script
# installs `every code='${IDLE_PINS}'` before its start and saves
# `lua 'return MCSM_PINS'` to ${OUT}/idle_pins.json, which
# `debug_run.dart --pin-idles=` takes. Run under the Wine lock.
set -eu
here=${0:A:h}
script=$1; out=$2; shift 2
mkdir -p $out
export OUT=${out:A} PIN_FRAMES=${PIN_FRAMES:-30} PIN_DT=${PIN_DT:-0.033333335}
for kv in "$@"; do export "$kv"; done
export IDLE_PINS=$(grep -v '^--' $here/idle_pins.lua | tr '\n' ' ' |
  sed "s/\${PIN_AT}/$PIN_AT/g; s/\${PIN_FRAMES}/$PIN_FRAMES/g; s/\${PIN_DT}/$PIN_DT/g")
repo=${here:h:h:h:h}
cd $repo
timeout 900 dart tools/oracle/harness.dart --timeout=600 run $script
