#!/bin/bash
# wrist_lua.sh <out.jsonl> <clip> <time> <lua>…: Jesse at the Ep203 Prison Office debug start plays <clip> alone
# (research/2026-11-03/s2a2/cspk2_oracle.lua) at <time>; for each <lua> chunk, runs it, steps 8 frames and appends
# {"lua", "ret", "sample"} to <out.jsonl> (CAP=1: and the frame). Run from the worktree root under the coordinator's winelock.sh --s2 <name>.
set -uo pipefail
H=(dart tools/oracle/harness.dart)
out=$1; clip=$2; t=$3; shift 3; : > $out
tools/oracle/wine/season2/start.sh
"${H[@]}" dt 0.0333333
"${H[@]}" debug-start Minecraft203 "Prison Office"
"${H[@]}" waitframes 400 300
"${H[@]}" pause
"${H[@]}" lua "$(cat research/2026-11-03/s2a2/cspk2_oracle.lua)"
"${H[@]}" lua "return S2A2.play('$clip', nil, false)"
"${H[@]}" step 1 0.0333333
i=0
for chunk in "$@"; do
  i=$((i + 1))
  ret=$("${H[@]}" lua "$chunk")
  "${H[@]}" lua "return S2A2.set(S2A2.T or $t, 0)" > /dev/null
  "${H[@]}" step 7 0.0333333 > /dev/null
  # CAP=1: the frame of each sample, fetched to <out>.cap/<i>.
  [[ -n ${CAP:-} ]] && "${H[@]}" capture C:/mcsm/oracle/harness/anim3/$i 1 1 > /dev/null
  "${H[@]}" step 1 0.0333333 > /dev/null
  [[ -n ${CAP:-} ]] && { "${H[@]}" capture-stop > /dev/null; mkdir -p $out.cap; "${H[@]}" fetch C:/mcsm/oracle/harness/anim3/$i $out.cap > /dev/null; }
  python3 -I -c 'import json,sys; print(json.dumps({"lua": sys.argv[1], "ret": sys.argv[2], "mirrored": False, "sample": json.loads(sys.argv[3])}))' \
    "$chunk" "$ret" "$("${H[@]}" lua 'return S2A2.read()')" >> $out
done
