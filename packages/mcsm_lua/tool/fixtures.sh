#!/bin/sh
# Compile our own fixture programs (test/fixtures/*.lua) with the reference oracle's luac.
set -eu
ORACLE=${MCSM_LUA52F:-/Volumes/external/mcsm-data/tools/lua52f}
cd "$(dirname "$0")/../test/fixtures"
for f in *.lua; do "$ORACLE/luac52f" -o "${f%.lua}.luac" "$f"; done
