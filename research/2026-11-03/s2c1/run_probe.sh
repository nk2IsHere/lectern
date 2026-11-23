#!/bin/zsh
# Runs the S2 Lua profile probe (packages/mcsm_lua/test/native/s2/probe.lua)
# in Minecraft2.exe through the S2 harness's `lua` command, one file per
# section, for `dart run tool/s2_probe.dart <dir> --oracle=<out>`.
# Run from a worktree under the coordinator's `winelock.sh --s2 <name>`:
#   run_probe.sh <out dir> [restart] [section...]
set -u
OUT=$1; shift
H=(dart tools/oracle/harness.dart --season=2 --timeout=120)
if [[ ${1:-} == restart ]]; then shift; $H restart || exit 1; sleep 5; fi
src=$(cat packages/mcsm_lua/test/native/s2/probe.lua)
$H call lua "$(jq -n --arg c "PROBE = load([==[$src]==], '=probe')() return 1" '{code:$c}')" || exit 1
secs=("$@")
if [[ ${#secs} -eq 0 ]]; then
  secs=($(sed -n "/^const probeSections/,/^];/p" packages/mcsm_lua/test/native/s2/probe_runner.dart | grep -o "'[a-z0-9:]*'" | tr -d "'"))
fi
for s in $secs; do
  if [[ $s == sweep:* ]]; then c="return PROBE.sweep('${s#sweep:}')"; else c="return PROBE.$s()"; fi
  $H call lua "$(jq -n --arg c "$c" '{code:$c}')" > $OUT/$s.json || echo "FAILED $s"
  jq -r '.[0]' $OUT/$s.json > $OUT/$s.txt
  echo "$s $(wc -l < $OUT/$s.txt)"
done
