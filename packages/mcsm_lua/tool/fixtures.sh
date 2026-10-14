#!/bin/sh
# Compile our own fixture programs (test/fixtures/*.lua) with the reference oracle's luac.
set -eu
# MCSM_DATA: the environment, else the repo's .env, else <repo>/data.
repo=$(cd "$(dirname "$0")/../../.." && pwd)
if [ -z "${MCSM_DATA:-}" ] && [ -f "$repo/.env" ]; then set -a; . "$repo/.env"; set +a; fi
MCSM_DATA=${MCSM_DATA:-$repo/data}
case $MCSM_DATA in /*) ;; *) MCSM_DATA=$repo/$MCSM_DATA ;; esac
ORACLE=${MCSM_LUA52F:-$MCSM_DATA/tools/lua52f}
cd "$(dirname "$0")/../test/fixtures"
for f in *.lua; do "$ORACLE/luac52f" -o "${f%.lua}.luac" "$f"; done
