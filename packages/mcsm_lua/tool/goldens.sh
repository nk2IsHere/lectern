#!/bin/sh
# Regenerate the reference-oracle goldens for our own Lua test programs:
# test/corpus/<name>.lua -> golden/<name>.luac (luac52f) and golden/<name>.out (lua52f
# stdout+stderr; a non-zero exit adds a final "exit <n>" line). The oracle is the research-only
# PUC-Rio 5.2.3 float build (formats/telltale/lua-runtime.md, "The reference oracle").
# usage: sh tool/goldens.sh [name...]   (default: every name in test/corpus/programs.txt)
set -eu
# MCSM_DATA: the environment, else the repo's .env, else <repo>/data.
repo=$(cd "$(dirname "$0")/../../.." && pwd)
if [ -z "${MCSM_DATA:-}" ] && [ -f "$repo/.env" ]; then set -a; . "$repo/.env"; set +a; fi
MCSM_DATA=${MCSM_DATA:-$repo/data}
case $MCSM_DATA in /*) ;; *) MCSM_DATA=$repo/$MCSM_DATA ;; esac
ORACLE=${MCSM_LUA52F:-$MCSM_DATA/tools/lua52f}
cd "$(dirname "$0")/../test/corpus"
names="$*"
[ -n "$names" ] || names=$(grep -v '^#' programs.txt)
for n in $names; do
  "$ORACLE/luac52f" -o "golden/$n.luac" "$n.lua"
  rc=0
  "$ORACLE/lua52f" "golden/$n.luac" > "golden/$n.out" 2>&1 || rc=$?
  [ "$rc" = 0 ] || echo "exit $rc" >> "golden/$n.out"
done
