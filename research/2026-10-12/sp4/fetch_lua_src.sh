#!/bin/sh
# Fetch the stock PUC-Rio Lua 5.2.3 sources for the research-only reference oracle
# (build_ref_lua.sh) onto the data drive, checked against lua.org's published checksums.
# Not vendored in the repo.
#
# usage: sh fetch_lua_src.sh [destdir]   (default /Volumes/external/mcsm-data/reference)
set -eu
DEST=${1:-/Volumes/external/mcsm-data/reference}
mkdir -p "$DEST"
cd "$DEST"
[ -f lua-5.2.3.tar.gz ] || curl -fsSL https://www.lua.org/ftp/lua-5.2.3.tar.gz -o lua-5.2.3.tar.gz
[ "$(md5 -q lua-5.2.3.tar.gz)" = dc7f94ec6ff15c985d2d6ad0f1b35654 ] || { echo "md5 mismatch" >&2; exit 1; }
[ "$(shasum -a 1 lua-5.2.3.tar.gz | cut -d' ' -f1)" = 926b7907bc8d274e063d42804666b40a3f3c124c ] || { echo "sha1 mismatch" >&2; exit 1; }
tar xzf lua-5.2.3.tar.gz
ls "$DEST/lua-5.2.3/src/lvm.c"
