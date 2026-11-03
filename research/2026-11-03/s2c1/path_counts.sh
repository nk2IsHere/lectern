#!/bin/zsh
# Counts the engine functions S2's Lua calls from the debug start's
# "Treasure Room Intro" button to the first timed choice: every engine
# global the scripts call is wrapped in a counter after the project switch
# (which resets the Lua state; the scene load does not), at 1/30 s.
# Run from a worktree under `winelock.sh --s2 <name>`:
#   path_counts.sh <s2_engine_names.json> <s2_lua_bindings.tsv> <out dir>
set -u
NAMES=$1; TSV=$2; OUT=$3
H=(dart tools/oracle/harness.dart --season=2 --timeout=900)
list=$(python3 -I -c "
import csv, json, sys
d = json.load(open(sys.argv[1]))
t = {r['name'] for r in csv.DictReader(open(sys.argv[2]), delimiter='\t')}
print(','.join('\"%s\"' % n for n in sorted(d['calls2']) if n in t))" $NAMES $TSV)
wrap="local names = {$list}
WRAP_COUNTS = WRAP_COUNTS or {}
if not WRAP_MARK then
  for _, k in ipairs(names) do
    local f = rawget(_G, k)
    if type(f) == 'function' then
      rawset(_G, k, function(...) WRAP_COUNTS[k] = (WRAP_COUNTS[k] or 0) + 1 return f(...) end)
    end
  end
  WRAP_MARK = true
end"
$H restart || exit 1
sleep 5
$H dt 0.0333333
$H h switch '"Minecraft201"'
$H call wait "$(jq -n '{lua:"SubProject_GetCurrent() == \"Minecraft201\" and H.debug_count() > 0", timeout:180}')"
$H call lua "$(jq -n --arg c "$wrap return 1" '{code:$c}')"
$H h debug_press '"Treasure Room Intro"'
$H call wait "$(jq -n --arg c "$wrap return #H.choices() > 0 and H.imap_active('Dialog')" '{lua:$c, timeout:900}')"
$H call lua "$(jq -n '{code:"return WRAP_MARK, WRAP_COUNTS"}')" > $OUT/path_counts.json
